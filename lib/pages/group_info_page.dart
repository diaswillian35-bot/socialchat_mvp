import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../services/dm_block.dart';
import '../services/chat_rules_filter.dart';
import '../services/objectionable_content_filter.dart';
import '../l10n/app_texts.dart';
import '../services/block_service.dart';
import '../services/block_visibility.dart';
import '../services/group_ban_service.dart';
import '../services/group_cover_upload.dart';
import '../services/group_create_flow.dart';
import '../services/group_discovery_logic.dart';
import '../services/group_hidden_prefs_service.dart';
import '../services/group_lifecycle_service.dart';
import '../services/group_location_normalize.dart';
import '../services/group_roles_service.dart';
import '../services/group_role_policy.dart';
import '../services/group_role_error.dart';
import '../services/group_settings_service.dart';
import '../services/group_join_request_service.dart';
import '../services/group_pending_join_badge_logic.dart';
import '../services/international_chat_service.dart';
import '../services/iso_country_names.dart';
import '../widgets/blocked_uids_builder.dart';
import '../widgets/group_city_picker.dart';
import '../widgets/remdy_keyboard_caps.dart';
import '../widgets/group_bio_field.dart';
import '../widgets/group_invite_share_button.dart';
import '../widgets/group_pending_request_row.dart';
import '../widgets/international_premium_dialog.dart';
import 'chat_page.dart';
import '../services/profile_action_gate.dart';
import '../features/audio_rooms/audio_room_service.dart';
import '../features/audio_rooms/audio_room_switch_row.dart';
import '../services/admin_access.dart';
import 'package:cloud_functions/cloud_functions.dart';

class GroupInfoPage extends StatefulWidget {
  final String groupId;

  const GroupInfoPage({
    super.key,
    required this.groupId,
  });

  @override
  State<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends State<GroupInfoPage>
    with BlockedUidsListenable {
  static const Color _text = Color(0xFF111827);
  static const Color _muted = Color(0xFF6B7280);
  static const Color _border = Color(0xFFE5E7EB);
  static const Color _remdyBlue = Color(0xFF313A5F);

  String _buildInviteLink(String code) {
    return "https://remdy.app/g/$code";
  }

  String _loadedLocaleCode = '';
  String _groupCode = '';

  final ImagePicker _picker = ImagePicker();
  /// Capa escolhida e ainda não salva (prévia local; sobe no Salvar).
  XFile? _pendingCover;

  bool _loading = true;
  bool _saving = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _groupSub;
  String? _busyJoinRequestUid;

  Map<String, dynamic>? _groupData;
  List<Map<String, dynamic>> _membersData = [];

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  DocumentReference<Map<String, dynamic>> get _groupRef =>
      FirebaseFirestore.instance.collection('groups').doc(widget.groupId);

  @override
  void initState() {
    super.initState();
    _groupSub = _groupRef.snapshots().listen((snap) {
      if (!mounted) return;
      final data = snap.data() ?? {};
      setState(() {
        _groupData = data;
        _groupCode = (data['inviteCode'] ?? '').toString().trim();
      });
    });
    _loadAll();
  }

  @override
  void dispose() {
    _groupSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final locale = Localizations.localeOf(context);
    final nextCode = '${locale.languageCode}_${locale.countryCode ?? ''}';

    if (_loadedLocaleCode == nextCode) return;
    _loadedLocaleCode = nextCode;

    AppTexts.load(locale).then((_) {
      if (mounted) setState(() {});
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(12),
      ),
    );
  }

  Future<void> _loadAll() async {
    final t = AppTexts.current;

    setState(() => _loading = true);

    try {
      final groupSnap = await _groupRef.get();
      final data = groupSnap.data() ?? {};
      _groupData = data;
      _groupCode = (data['inviteCode'] ?? '').toString().trim();

      final membersRaw = data['members'];
      final memberIds = (membersRaw is List)
          ? membersRaw
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
          : <String>[];

      final loadedMembers = <Map<String, dynamic>>[];

      for (final uid in memberIds) {
        try {
          final userSnap = await FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .get();
          final u = userSnap.data() ?? {};

          loadedMembers.add({
            'uid': uid,
            'name': (u['name'] ?? t.get('user')).toString(),
            'photoUrl': (u['photoUrl'] ?? '').toString(),
            'avatarUrl': (u['avatarUrl'] ?? '').toString(),
          });
        } catch (_) {
          loadedMembers.add({
            'uid': uid,
            'name': t.get('user'),
            'photoUrl': '',
            'avatarUrl': '',
          });
        }
      }

      if (!mounted) return;
      setState(() {
        _membersData = loadedMembers;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _toast('${t.get('errorLoadingGroup')}: $e');
    }
  }

  bool get _isAdmin {
    final myUid = _uid;
    if (myUid == null) return false;

    final adminsRaw = _groupData?['admins'];
    final admins = (adminsRaw is List)
        ? adminsRaw
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];

    return admins.contains(myUid);
  }

  bool get _isOwner {
    final myUid = _uid;
    if (myUid == null) return false;
    final ownerId = (_groupData?['ownerId'] ?? '').toString().trim();
    return ownerId.isNotEmpty && ownerId == myUid;
  }

  bool get _canModerate => _isOwner || _isAdmin;

  bool _canActOn(String targetUid, String action) => GroupRolePolicy.can(
        _groupData ?? <String, dynamic>{}, _uid ?? '', targetUid, action);

  String get _ownerId => (_groupData?['ownerId'] ?? '').toString().trim();

  Future<void> _confirmBanUser(Map<String, dynamic> m) async {
    final t = AppTexts.current;
    final targetUid = (m['uid'] ?? '').toString().trim();
    final name = (m['name'] ?? t.get('user')).toString();
    if (targetUid.isEmpty || targetUid == _uid || targetUid == _ownerId) {
      return;
    }
    if (!_canActOn(targetUid, 'ban')) return;

    final reasonC = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(t.get('group_ban_user')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.get('group_ban_confirm_message')),
              const SizedBox(height: 12),
              Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonC,
                textCapitalization: RemdyKeyboardCaps.sentences,
                maxLength: 300,
                decoration: InputDecoration(
                  labelText: t.get('group_ban_reason'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.get('cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.get('group_ban_user')),
            ),
          ],
        );
      },
    );

    final reason = reasonC.text.trim();
    reasonC.dispose();

    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      await GroupBanService.banMember(
        groupId: widget.groupId,
        targetUid: targetUid,
        reason: reason,
      );
      _toast(t.get('group_ban_success'));
      await _loadAll();
    } on FirebaseFunctionsException catch (e) {
      _toast(
          '${t.get(GroupBanService.messageForFunctionsError(e))}: ${groupRoleErrorText(e)}');
    } catch (e) {
      _toast('${t.get('group_ban_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmUnbanUser({
    required String targetUid,
    required String name,
  }) async {
    final t = AppTexts.current;
    if (!_canModerate || targetUid.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.get('group_unban_user')),
        content: Text(name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.get('group_unban_user')),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      await GroupBanService.unbanMember(
        groupId: widget.groupId,
        targetUid: targetUid,
      );
      _toast(t.get('group_unban_success'));
    } on FirebaseFunctionsException catch (e) {
      _toast(
        '${t.get('group_unban_error')}: ${groupRoleErrorText(e)}',
      );
    } catch (e) {
      _toast('${t.get('group_unban_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _bannedUsersCard() {
    final t = AppTexts.current;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.get('group_banned_users'),
            style: const TextStyle(
              color: _text,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _groupRef
                .collection('bannedUsers')
                .where('isActive', isEqualTo: true)
                .snapshots(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              final docs = snap.data?.docs ?? [];
              if (docs.isEmpty) {
                return Text(
                  t.get('group_no_banned_users'),
                  style: const TextStyle(
                    color: _muted,
                    fontWeight: FontWeight.w600,
                  ),
                );
              }

              return Column(
                children: docs.map((doc) {
                  final d = doc.data();
                  final banUid = (d['uid'] ?? doc.id).toString();
                  final name = (d['name'] ?? t.get('user')).toString();
                  final photo = (d['photoUrl'] ?? '').toString().trim();
                  final reason = (d['reason'] ?? '').toString().trim();
                  final byName = (d['bannedByName'] ?? '').toString().trim();
                  final bannedAt = d['bannedAt'];
                  String when = '';
                  if (bannedAt is Timestamp) {
                    final dt = bannedAt.toDate();
                    when =
                        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
                  }

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _border),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            width: 42,
                            height: 42,
                            color: const Color(0xFFF1F5F9),
                            child: photo.isNotEmpty
                                ? Image.network(
                                    photo,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const Icon(Icons.person),
                                  )
                                : const Icon(Icons.person, color: _muted),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  color: _text,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              if (when.isNotEmpty)
                                Text(
                                  when,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (reason.isNotEmpty)
                                Text(
                                  reason,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 12,
                                  ),
                                ),
                              if (byName.isNotEmpty)
                                Text(
                                  byName,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () => _confirmUnbanUser(
                                    targetUid: banUid,
                                    name: name,
                                  ),
                          child: Text(t.get('group_unban_user')),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  String _prettyCountry(String s) {
    final code = GroupLocationNormalize.countryCode(s);
    if (code.isEmpty) return '--';
    final lang = Localizations.localeOf(context).toLanguageTag();
    return IsoCountryNames.displayName(code, lang);
  }

  String _joinPolicyLabel(String policy) {
    final t = AppTexts.current;

    switch (policy.trim().toLowerCase()) {
      case 'approval':
        return t.get('admin_approval');
      case 'inviteonly':
      case 'invite_only':
      case 'inviteonly ':
        return t.get('invite_only');
      default:
        return t.get('open_entry');
    }
  }

  String _joinPolicyValueFromLabel(String label) {
    final t = AppTexts.current;

    if (label == t.get('admin_approval')) {
      return 'approval';
    }
    if (label == t.get('invite_only')) {
      return 'inviteOnly';
    }
    return 'open';
  }

  Future<void> _saveSettings(Map<String, dynamic> changes) async {
    final t = AppTexts.current;
    if (!_isAdmin || _saving) return;

    if ((_groupData?['deleted'] as bool?) == true) {
      _toast(t.get('group_no_longer_available'));
      return;
    }

    final pending = _pendingCover;
    final allChanges = Map<String, dynamic>.from(changes);
    try {
      setState(() => _saving = true);
      if (pending != null) {
        try {
          final cover = await GroupCoverUpload.upload(
            groupId: widget.groupId,
            uid: _uid ?? 'unknown',
            file: pending,
          );
          allChanges['avatarUrl'] = cover.url;
          allChanges['avatarPath'] = cover.path;
        } catch (e, st) {
          _toast(t.get(GroupCoverUpload.errorKeyFor(e, st)));
          return;
        }
      }
      if (allChanges.isEmpty) return;
      await GroupSettingsService.updateSettings(
        groupId: widget.groupId,
        changes: allChanges,
      );
      if (mounted && identical(_pendingCover, pending)) {
        setState(() => _pendingCover = null);
      }
      await _loadAll();
      if (mounted) _toast(t.get('group_edit_success'));
    } on FirebaseFunctionsException catch (e) {
      _toast(t.get(GroupSettingsService.errorKey(e)));
    } catch (_) {
      _toast(t.get('group_edit_error'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editName() async {
    final t = AppTexts.current;
    if (!_isOwner || _saving) return;
    final controller = TextEditingController(
      text: (_groupData?['name'] ?? '').toString(),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(t.get('group_edit_name')),
        content: TextField(
          controller: controller,
          textCapitalization: RemdyKeyboardCaps.words,
          maxLength: 80,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.get('save')),
          ),
        ],
      ),
    );
    final name = controller.text.trim();
    controller.dispose();
    if (ok != true) return;
    if (name.length < 3) {
      _toast(t.get('group_edit_name_required'));
      return;
    }
    await _saveSettings({'name': name});
  }

  Future<void> _editCity() async {
    final t = AppTexts.current;
    if (!_isOwner || _saving) return;
    final current = GroupLocationNormalize.cityDisplayName(_groupData ?? {});
    final iso = GroupLocationNormalize.countryCode(
      _groupData?['countryCode'] ?? _groupData?['country'],
    ).toUpperCase();
    final picked = await showGroupCityPicker(
      context: context,
      countryIso2: iso.isEmpty ? 'CA' : iso,
      initialText: current,
    );
    if (picked == null || !mounted) return;
    final decision = GroupCreateFlow.resolveCity(
      required: true,
      typed: picked.display,
      selectedPlaceId: picked.placeId,
      selectedCityName: picked.cityName,
      selectedStateName: picked.stateName,
      selectedDisplay: picked.display,
      suggestions: const [],
      searched: false,
    );
    if (!decision.accepted) {
      _toast(
        '${t.get('field_pending')}: ${t.get(decision.messageKey ?? 'group_create_place_required')}',
      );
      return;
    }
    final scope = GroupLocationNormalize.scope(_groupData?['scope']);
    await _saveSettings({
      'scope': scope == 'region' ? 'region' : 'city',
      'placeId': decision.placeId,
      'city': decision.cityName,
      'cityName': decision.cityName,
      'stateName': decision.stateName,
      'displayLocation': decision.display,
      'countryCode': iso.toLowerCase(),
      'country': (_groupData?['country'] ?? '').toString(),
    });
  }

  Future<void> _editBio() async {
    final t = AppTexts.current;
    if (!_isAdmin || _saving) return;

    if ((_groupData?['deleted'] as bool?) == true) {
      _toast(t.get('group_no_longer_available'));
      return;
    }

    final controller = TextEditingController(
      text: (_groupData?['bio'] ?? '').toString(),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(t.get('editBio')),
        content: GroupBioField(
          controller: controller,
          decoration: InputDecoration(
            hintText: t.get('typeGroupBio'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.get('save')),
          ),
        ],
      ),
    );

    if (ok != true) return;

    if (controller.text.trim().length > GroupCreateFlow.bioMaxLength) {
      _toast(t.get('group_create_bio_too_long'));
      return;
    }

    await _saveSettings({
      'bio': controller.text.trim(),
    });
  }

  Future<void> _togglePrivate(bool value) async {
    if (!_isAdmin || _saving) return;

    await _saveSettings({
      'isPrivate': value,
    });
  }

  Future<void> _changeJoinPolicy(String? label) async {
    if (!_isAdmin || _saving || label == null) return;

    await _saveSettings({
      'joinPolicy': _joinPolicyValueFromLabel(label),
    });
  }

  /// Escolhe a capa: mostra a prévia na hora; só envia no Salvar,
  /// junto com os outros campos.
  Future<void> _pickGroupPhoto() async {
    final t = AppTexts.current;
    if (!_isAdmin || _saving) return;

    if ((_groupData?['deleted'] as bool?) == true) {
      _toast(t.get('group_no_longer_available'));
      return;
    }

    try {
      final file = await GroupCoverUpload.pick(_picker);
      if (file == null || !mounted) return;
      setState(() => _pendingCover = file);
    } catch (e, st) {
      _toast(t.get(GroupCoverUpload.errorKeyFor(e, st)));
    }
  }

  Future<void> _savePendingCover() => _saveSettings(const {});

  Future<void> _approveJoinRequest(String requestUid) async {
    final t = AppTexts.current;
    if (_busyJoinRequestUid != null) return;
    if (requestUid.isEmpty || requestUid == _uid) return;

    try {
      setState(() => _busyJoinRequestUid = requestUid);
      await GroupJoinRequestService.approveRequest(
        groupId: widget.groupId,
        requestUid: requestUid,
      );
      await _loadAll();
      if (!mounted) return;
      _toast(t.get('group_join_approve_success'));
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      _toast(t.get(GroupJoinRequestService.approveErrorKey(e)));
    } catch (_) {
      if (!mounted) return;
      _toast(t.get('group_join_approve_error'));
    } finally {
      if (mounted) setState(() => _busyJoinRequestUid = null);
    }
  }

  Future<void> _rejectJoinRequest(String requestUid) async {
    final t = AppTexts.current;
    if (_busyJoinRequestUid != null) return;
    if (requestUid.isEmpty || requestUid == _uid) return;

    try {
      setState(() => _busyJoinRequestUid = requestUid);
      await GroupJoinRequestService.rejectRequest(
        groupId: widget.groupId,
        requestUid: requestUid,
      );
      if (!mounted) return;
      _toast(t.get('group_join_reject_success'));
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      _toast(t.get(GroupJoinRequestService.rejectErrorKey(e)));
    } catch (_) {
      if (!mounted) return;
      _toast(t.get('group_join_reject_error'));
    } finally {
      if (mounted) setState(() => _busyJoinRequestUid = null);
    }
  }

  Future<void> _leaveGroup({bool alsoHide = false}) async {
    final t = AppTexts.current;
    final myUid = _uid;
    if (myUid == null) return;

    final membersRaw = _groupData?['members'];
    final members = (membersRaw is List)
        ? membersRaw.map((e) => e.toString()).toList()
        : <String>[];

    if (!members.contains(myUid) && !_isOwner) {
      _toast(t.get('youAreNoLongerInGroup'));
      return;
    }

    if (_isOwner) {
      _toast(t.get('group_owner_cannot_leave'));
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(
          alsoHide
              ? t.get('group_leave_and_hide')
              : t.get('leaveGroup'),
        ),
        content: Text(
          _isOwner
              ? t.get('group_transfer_leave_confirm')
              : alsoHide
                  ? t.get('group_leave_and_hide_confirm')
                  : t.get('group_leave_confirm'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(alsoHide ? t.get('group_leave_and_hide') : t.get('leave')),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      setState(() => _saving = true);
      await GroupLifecycleService.leaveGroup(groupId: widget.groupId);
      if (alsoHide) {
        final name = (_groupData?['name'] ?? '').toString();
        await GroupHiddenPrefsService().hideGroup(
          uid: myUid,
          groupId: widget.groupId,
          groupName: name,
        );
      }
      if (!mounted) return;
      _toast(
        alsoHide
            ? t.get('group_left_and_hidden_success')
            : t.get('group_left_success'),
      );
      Navigator.pop(context, true);
    } on FirebaseFunctionsException catch (e) {
      _toast('${t.get(GroupLifecycleService.leaveErrorKey(e))}: ${groupRoleErrorText(e)}');
    } catch (e) {
      _toast('${t.get('group_leave_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _hideGroupForMe() async {
    final t = AppTexts.current;
    final myUid = _uid;
    if (myUid == null) return;

    final isMember = GroupDiscoveryLogic.isParticipating(
      data: _groupData ?? {},
      uid: myUid,
    );
    if (isMember) {
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(t.get('group_hide_for_me')),
          content: Text(t.get('group_hide_must_leave_first')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t.get('cancel')),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _leaveGroup(alsoHide: true);
              },
              child: Text(t.get('group_leave_and_hide')),
            ),
          ],
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(t.get('group_hide_for_me')),
        content: Text(t.get('group_hide_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.get('group_hide_for_me')),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      setState(() => _saving = true);
      final name = (_groupData?['name'] ?? '').toString();
      await GroupHiddenPrefsService().hideGroup(
        uid: myUid,
        groupId: widget.groupId,
        groupName: name,
      );
      if (!mounted) return;
      _toast(t.get('group_hidden_success'));
      Navigator.pop(context, true);
    } catch (e) {
      _toast('${t.get('group_hide_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteGroup() async {
    final t = AppTexts.current;
    if (!_isOwner) return;

    final confirm1 = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(t.get('deleteGroup')),
        content: Text(t.get('group_delete_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.get('delete')),
          ),
        ],
      ),
    );
    if (confirm1 != true) return;

    final confirm2 = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(t.get('deleteGroup')),
        content: Text(t.get('group_delete_confirm_final')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.get('delete')),
          ),
        ],
      ),
    );
    if (confirm2 != true) return;

    try {
      setState(() => _saving = true);
      await GroupLifecycleService.deleteGroup(groupId: widget.groupId);
      if (!mounted) return;
      _toast(t.get('group_deleted_success'));
      Navigator.pop(context, true);
    } on FirebaseFunctionsException catch (e) {
      _toast(
        '${t.get(GroupLifecycleService.deleteErrorKey(e))}: ${groupRoleErrorText(e)}',
      );
    } catch (e) {
      _toast('${t.get('group_delete_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openPrivateChatFromMember(Map<String, dynamic> m) async {
    final t = AppTexts.current;
    final myUid = _uid;
    if (myUid == null) return;
    if (!await ProfileActionGate.ensure(context, kind: ProfileActionKind.dm)) {
      return;
    }
    if (!mounted) return;

    final otherUid = (m['uid'] ?? '').toString().trim();
    final otherName = (m['name'] ?? t.get('user')).toString().trim();

    if (otherUid.isEmpty) {
      _toast(t.get('invalidUser'));
      return;
    }

    if (!await BlockService.allowOpenPeer(otherUid)) {
      _toast(t.get('chat_unavailable_blocked'));
      return;
    }

    if (otherUid == myUid) {
      _toast(t.get('thisIsYourOwnProfile'));
      return;
    }

    try {
      final myData = await InternationalChatService.fetchActiveUserData(myUid);
      final otherData =
          await InternationalChatService.fetchActiveUserData(otherUid);

      if (myData == null || otherData == null) {
        if (mounted) _toast(t.get('profile_no_longer_available'));
        return;
      }

      final canSend = InternationalChatService.canSendMessage(
        senderData: myData,
        recipientData: otherData,
      );

      if (!canSend) {
        final exists = await InternationalChatService.conversationExists(
          myUid,
          otherUid,
        );
        if (!exists) {
          if (mounted) {
            await InternationalPremiumDialog.showStart(context);
          }
          return;
        }
      }

      if (!await InternationalChatService.conversationExists(myUid, otherUid) &&
          mounted &&
          await DmBlock.blocksNewChatAny(context, otherUid)) {
        return;
      }

      final conversationId =
          await InternationalChatService.getOrCreateConversation(
        myUid,
        otherUid,
      );

      if (!mounted) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatPage(
            conversationId: conversationId,
            otherUid: otherUid,
            otherName: otherName.isEmpty ? t.get('user') : otherName,
          ),
        ),
      );
    } on ConversationLookupException {
      if (mounted) {
        _toast(t.get('user_search_conversation_lookup_error'));
      }
    } catch (e) {
      _toast('${t.get('errorOpeningConversation')}: $e');
    }
  }

  Widget _headerEdit(String label, VoidCallback onTap) {
    return InkWell(
      onTap: _saving ? null : onTap,
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 13,
          decoration: TextDecoration.underline,
          decorationColor: Colors.white,
        ),
      ),
    );
  }

  Widget _groupHeader() {
    final t = AppTexts.current;

    final name = (_groupData?['name'] ?? t.get('group')).toString().trim();
    final location = GroupDiscoveryLogic.cardLocation(_groupData ?? {});
    final country = _prettyCountry(location.country);
    final locationText = location.countryOnly
        ? country
        : location.scope == 'region'
            ? '${t.get('groups_region_of_city').replaceAll('{city}', location.city)} · $country'
            : '${location.city.isEmpty ? "--" : location.city} · $country';
    final bio = (_groupData?['bio'] ?? '').toString().trim();
    final avatarUrl = (_groupData?['avatarUrl'] ?? '').toString().trim();
    final isPrivate = _groupData?['isPrivate'] == true;
    final joinPolicy = (_groupData?['joinPolicy'] ?? 'open').toString();
    final membersCount = _membersData.length;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_remdyBlue, Color(0xFF264E9A)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white24),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: _pendingCover != null
                      ? Image.file(
                          File(_pendingCover!.path),
                          key: ValueKey(_pendingCover!.path),
                          width: 91,
                          height: 91,
                          fit: BoxFit.cover,
                        )
                      : avatarUrl.isNotEmpty
                      ? Image.network(
                          avatarUrl,
                          width: 91,
                          height: 91,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.groups_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        )
                      : const Icon(
                          Icons.groups_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                ),
              ),
              if (_isAdmin)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: InkWell(
                    onTap: _saving ? null : _pickGroupPhoto,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white),
                      ),
                      child: const Icon(
                        Icons.camera_alt_rounded,
                        size: 16,
                        color: _remdyBlue,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? t.get('group') : name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$locationText • $membersCount ${membersCount == 1 ? t.get('member_singular') : t.get('member_plural')}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    height: 1.3,
                  ),
                ),
                if (_isOwner || _isAdmin) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (_isOwner)
                        _headerEdit(t.get('group_edit_name'), _editName),
                      if (_isOwner)
                        _headerEdit(t.get('group_edit_city'), _editCity),
                      if (_isAdmin)
                        _headerEdit(t.get('editBio'), _editBio),
                      if (_isAdmin)
                        _headerEdit(t.get('group_edit_cover'), _pickGroupPhoto),
                      if (_isAdmin && _pendingCover != null)
                        _headerEdit(t.get('save'), _savePendingCover),
                      if (_isAdmin && _pendingCover != null)
                        _headerEdit(
                          t.get('remove'),
                          () => setState(() => _pendingCover = null),
                        ),
                    ],
                  ),
                ],
                if (bio.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    bio,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _pill(
                      icon: isPrivate ? Icons.lock : Icons.lock_open,
                      text: isPrivate ? t.get('private') : t.get('public'),
                    ),
                    _pill(
                      icon: Icons.how_to_reg_rounded,
                      text: _joinPolicyLabel(joinPolicy),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill({required IconData icon, required String text}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }

  Future<void> _confirmPromote(Map<String, dynamic> m, {String role = 'admin'}) async {
    final t = AppTexts.current;
    final targetUid = (m['uid'] ?? '').toString().trim();
    if (!_isOwner || targetUid.isEmpty || targetUid == _ownerId) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.get(role == 'moderator' ? 'group_promote_moderator' : 'group_promote_admin')),
        content: Text(t.get(role == 'moderator' ? 'group_promote_moderator_confirm' : 'group_promote_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.get(role == 'moderator' ? 'group_promote_moderator' : 'group_promote_admin')),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _saving = true);
    try {
      await GroupRolesService.promoteAdmin(
        groupId: widget.groupId,
        targetUid: targetUid,
        role: role,
      );
      _toast(t.get('group_role_updated_success'));
      await _loadAll();
    } on FirebaseFunctionsException catch (e) {
      _toast('${t.get('group_promote_error')}: ${groupRoleErrorText(e)}');
    } catch (e) {
      _toast('${t.get('group_promote_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDemote(Map<String, dynamic> m) async {
    final t = AppTexts.current;
    final targetUid = (m['uid'] ?? '').toString().trim();
    if (!_isOwner || targetUid.isEmpty || targetUid == _ownerId) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.get('group_demote_admin')),
        content: Text(t.get('group_demote_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.get('group_demote_admin')),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _saving = true);
    try {
      await GroupRolesService.demoteAdmin(
        groupId: widget.groupId,
        targetUid: targetUid,
      );
      _toast(t.get('group_role_updated_success'));
      await _loadAll();
    } on FirebaseFunctionsException catch (e) {
      _toast('${t.get('group_demote_error')}: ${groupRoleErrorText(e)}');
    } catch (e) {
      _toast('${t.get('group_demote_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmRemoveMember(Map<String, dynamic> m) async {
    final t = AppTexts.current;
    final targetUid = (m['uid'] ?? '').toString().trim();
    if (targetUid.isEmpty || targetUid == _uid || targetUid == _ownerId) {
      return;
    }

    if (!_canActOn(targetUid, 'remove')) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.get('group_remove_member')),
        content: Text(t.get('group_remove_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.get('group_remove_member')),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _saving = true);
    try {
      await GroupRolesService.removeMember(
        groupId: widget.groupId,
        targetUid: targetUid,
      );
      _toast(t.get('group_remove_success'));
      await _loadAll();
    } on FirebaseFunctionsException catch (e) {
      _toast('${t.get('group_remove_error')}: ${groupRoleErrorText(e)}');
    } catch (e) {
      _toast('${t.get('group_remove_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _roleBadge({required String label, required bool filled}) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: filled
            ? Theme.of(context).colorScheme.primaryContainer
            : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _border),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: filled ? _remdyBlue : _muted,
          fontWeight: FontWeight.w800,
          fontSize: 11.5,
        ),
      ),
    );
  }

  Widget _memberTile(Map<String, dynamic> m) {
    final t = AppTexts.current;

    final uid = (m['uid'] ?? '').toString();
    final name = (m['name'] ?? t.get('user')).toString();
    final photoUrl = (m['photoUrl'] ?? '').toString().trim();
    final avatarUrl = (m['avatarUrl'] ?? '').toString().trim();
    final pic = photoUrl.isNotEmpty ? photoUrl : avatarUrl;

    final role = GroupRolePolicy.roleOf(_groupData ?? {}, uid);
    final isOwnerUser = role == 'owner';
    final isAdminUser = role == 'admin';
    final isModeratorUser = role == 'moderator';
    final isMe = uid == _uid;
    final canPromote = _canActOn(uid, 'promote') && !isAdminUser;
    final canPromoteModerator = _canActOn(uid, 'promote') && !isModeratorUser && !isAdminUser;
    final canDemote = _canActOn(uid, 'demote') && (isAdminUser || isModeratorUser);
    final canRemove = _canActOn(uid, 'remove');
    final canBan = _canActOn(uid, 'ban');
    final showMenu = canPromote || canPromoteModerator || canDemote || canRemove || canBan;
    final roleLabel = t.get(isOwnerUser ? 'group_role_owner'
        : isAdminUser ? 'group_role_admin'
        : isModeratorUser ? 'group_role_moderator' : 'group_role_member');

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openPrivateChatFromMember(m),
      child: Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _border),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                width: 44,
                height: 44,
                color: const Color(0xFFF1F5F9),
                child: pic.isNotEmpty
                    ? Image.network(
                        pic,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(Icons.person),
                      )
                    : const Icon(Icons.person, color: _muted),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: _text,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    children: [
                      _roleBadge(
                        label: roleLabel,
                        filled: isOwnerUser || isAdminUser,
                      ),
                      if (isMe) _roleBadge(label: t.get('you'), filled: false),
                    ],
                  ),
                ],
              ),
            ),
            if (showMenu)
              PopupMenuButton<String>(
                enabled: !_saving,
                onSelected: (value) {
                  switch (value) {
                    case 'promote':
                      _confirmPromote(m);
                      break;
                    case 'moderator':
                      _confirmPromote(m, role: 'moderator');
                      break;
                    case 'demote':
                      _confirmDemote(m);
                      break;
                    case 'remove':
                      _confirmRemoveMember(m);
                      break;
                    case 'ban':
                      _confirmBanUser(m);
                      break;
                  }
                },
                itemBuilder: (context) => [
                  if (canPromote)
                    PopupMenuItem(
                      value: 'promote',
                      child: Text(t.get('group_promote_admin')),
                    ),
                  if (canPromoteModerator)
                    PopupMenuItem(
                      value: 'moderator',
                      child: Text(t.get('group_promote_moderator')),
                    ),
                  if (canDemote)
                    PopupMenuItem(
                      value: 'demote',
                      child: Text(t.get('group_demote_admin')),
                    ),
                  if (canRemove)
                    PopupMenuItem(
                      value: 'remove',
                      child: Text(t.get('group_remove_member')),
                    ),
                  if (canBan)
                    PopupMenuItem(
                      value: 'ban',
                      child: Text(t.get('group_ban_user')),
                    ),
                ],
              )
            else
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF9CA3AF),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pendingRequestsCard() {
    return _card(
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _groupRef
            .collection('pendingRequests')
            .where('status', isEqualTo: 'pending')
            .snapshots(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            );
          }

          final docs = snap.data?.docs ?? [];
          final badgeLabel =
              GroupPendingJoinBadgeLogic.formatBadge(docs.length);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      AppTexts.current.get('group_pending_requests'),
                      style: const TextStyle(
                        color: _text,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (badgeLabel != null)
                    Container(
                      constraints: const BoxConstraints(
                        minWidth: 22,
                        minHeight: 22,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: Color(0xFFDC2626),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        badgeLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (docs.isEmpty)
                Text(
                  AppTexts.current.get('group_no_pending_requests'),
                  style: const TextStyle(
                    color: _muted,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                Column(
                  children: docs.map((reqDoc) {
                    final req = reqDoc.data();
                    final requestUid = reqDoc.id.trim().isNotEmpty
                        ? reqDoc.id.trim()
                        : (req['uid'] ?? '').toString().trim();
                    final busyThis = _busyJoinRequestUid == requestUid;
                    final busyAny = _busyJoinRequestUid != null;

                    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      future: FirebaseFirestore.instance
                          .collection('users')
                          .doc(requestUid)
                          .get(),
                      builder: (context, userSnap) {
                        final userData = userSnap.data?.data() ?? {};
                        final userName =
                            (userData['name'] ?? AppTexts.current.get('user')).toString().trim();
                        final photoUrl =
                            (userData['photoUrl'] ?? '').toString().trim();
                        final avatarUrl =
                            (userData['avatarUrl'] ?? '').toString().trim();
                        final pic =
                            photoUrl.isNotEmpty ? photoUrl : avatarUrl;

                        return GroupPendingRequestRow(
                          userName: userName.isEmpty ? AppTexts.current.get('user') : userName,
                          avatar: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 42,
                              height: 42,
                              color: const Color(0xFFF1F5F9),
                              child: pic.isNotEmpty
                                  ? Image.network(
                                      pic,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          const Icon(Icons.person),
                                    )
                                  : const Icon(Icons.person, color: _muted),
                            ),
                          ),
                          rejectLabel:
                              AppTexts.current.get('group_join_reject'),
                          approveLabel:
                              AppTexts.current.get('group_join_approve'),
                          onReject: () => _rejectJoinRequest(requestUid),
                          onApprove: () => _approveJoinRequest(requestUid),
                          busy: busyThis,
                          busyAny: busyAny,
                          borderColor: _border,
                          textColor: _text,
                          mutedColor: _muted,
                          primaryColor: _remdyBlue,
                        );
                      },
                    );
                  }).toList(),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _settingsCard({
    required AppTexts t,
    required bool isPrivate,
    required String joinPolicy,
  }) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.get('settings'),
            style: const TextStyle(
              color: _text,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 14),
          if ((_groupData?['scope'] ?? '').toString() == 'region') ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest
                    .withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.get('create_group_region_radius_title'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.get('create_group_region_radius_description'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              const Icon(Icons.lock, color: _muted, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t.get('private_group'),
                  style: const TextStyle(
                    color: _text,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              Switch(
                value: isPrivate,
                activeThumbColor: Colors.white,
                activeTrackColor: _remdyBlue,
                inactiveThumbColor: const Color(0xFF6B7280),
                inactiveTrackColor: const Color(0xFFE5E7EB),
                trackOutlineColor: WidgetStateProperty.resolveWith<Color?>(
                  (states) {
                    if (states.contains(WidgetState.selected)) {
                      return _remdyBlue;
                    }
                    return const Color(0xFFE5E7EB);
                  },
                ),
                onChanged: _isAdmin && !_saving ? _togglePrivate : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.how_to_reg_rounded,
                color: _muted,
                size: 18,
              ),
              const SizedBox(width: 10),
              Text(
                t.get('entry'),
                style: const TextStyle(
                  color: _text,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Theme(
                  data: Theme.of(context).copyWith(
                    canvasColor: Colors.white,
                    colorScheme: Theme.of(context).colorScheme.copyWith(
                          primary: _remdyBlue,
                        ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _joinPolicyLabel(joinPolicy),
                      isExpanded: true,
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: _muted,
                      ),
                      style: const TextStyle(
                        color: _text,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: t.get('open_entry'),
                          child: Text(t.get('open_entry')),
                        ),
                        DropdownMenuItem(
                          value: t.get('admin_approval'),
                          child: Text(t.get('admin_approval')),
                        ),
                        DropdownMenuItem(
                          value: t.get('invite_only'),
                          child: Text(t.get('invite_only')),
                        ),
                      ],
                      onChanged:
                          _isAdmin && !_saving ? _changeJoinPolicy : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===== b44: bot moderador do grupo (dono/admin) =====
  bool _modBotSaving = false;

  Future<void> _saveModBot(Map<String, dynamic> changes) async {
    final t = AppTexts.current;
    if (!_canModerate || _modBotSaving) return;
    final prev = Map<String, dynamic>.from(
        (_groupData?['modBot'] as Map?)?.cast<String, dynamic>() ?? const {});
    setState(() {
      _modBotSaving = true;
      _groupData = {
        ...?_groupData,
        'modBot': {...prev, ...changes},
      };
    });
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('updateGroupModBot')
          .call(<String, dynamic>{'groupId': widget.groupId, 'changes': changes});
      _toast(t.get('bot_settings_saved'));
    } catch (_) {
      if (mounted) {
        setState(() => _groupData = {...?_groupData, 'modBot': prev});
      }
      _toast(t.get('save_error'));
    } finally {
      if (mounted) setState(() => _modBotSaving = false);
    }
  }

  Future<void> _editModBotRules() async {
    final t = AppTexts.current;
    if (!_canModerate || _modBotSaving) return;
    final controller =
        TextEditingController(text: ChatRulesFilter.botRules(_groupData));
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(t.get('bot_rules_edit')),
        content: TextField(
          controller: controller,
          maxLines: 6,
          maxLength: ChatRulesFilter.rulesMax,
          textCapitalization: RemdyKeyboardCaps.sentences,
          decoration: InputDecoration(
            hintText: t.get('bot_default_rules'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.get('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.get('save')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final rules = controller.text.trim();
    final reject = ObjectionableContentFilter.rejectReason(rules);
    if (rules.isNotEmpty && reject != null) {
      _toast(t.get(reject));
      return;
    }
    await _saveModBot({'rules': rules});
  }

  Widget _modBotCard(AppTexts t) {
    bool flag(String k) => ChatRulesFilter.botFlag(_groupData, k);
    final rules = ChatRulesFilter.botRules(_groupData);
    final busy = _modBotSaving || _saving;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.get('bot_settings_title'),
            style: const TextStyle(
              color: _text,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            t.get('bot_settings_info'),
            style: const TextStyle(
              color: _muted,
              fontWeight: FontWeight.w600,
              fontSize: 13,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          AudioRoomSwitchRow(
            key: const Key('modbot_welcome'),
            icon: Icons.waving_hand_outlined,
            label: t.get('bot_welcome_toggle'),
            value: flag('welcomeEnabled'),
            onChanged: busy ? null : (v) => _saveModBot({'welcomeEnabled': v}),
          ),
          AudioRoomSwitchRow(
            key: const Key('modbot_links'),
            icon: Icons.link_off_rounded,
            label: t.get('bot_block_links'),
            value: flag('blockLinks'),
            onChanged: busy ? null : (v) => _saveModBot({'blockLinks': v}),
          ),
          AudioRoomSwitchRow(
            key: const Key('modbot_phones'),
            icon: Icons.phone_disabled_outlined,
            label: t.get('bot_block_phones'),
            value: flag('blockPhones'),
            onChanged: busy ? null : (v) => _saveModBot({'blockPhones': v}),
          ),
          AudioRoomSwitchRow(
            key: const Key('modbot_profanity'),
            icon: Icons.do_not_disturb_on_outlined,
            label: t.get('bot_block_profanity'),
            value: flag('blockProfanity'),
            onChanged: busy ? null : (v) => _saveModBot({'blockProfanity': v}),
          ),
          const SizedBox(height: 8),
          InkWell(
            key: const Key('modbot_rules'),
            onTap: busy ? null : _editModBotRules,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.rule_rounded, color: _muted, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.get('bot_rules_edit'),
                          style: const TextStyle(
                            color: _text,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          rules.isEmpty ? t.get('bot_default_rules') : rules,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.edit_outlined, color: _muted, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Aviso de "sala ao vivo" deste grupo (preferência pessoal do membro).
  Widget _audioRoomPushCard(AppTexts t) {
    final me = _uid!;
    final svc = AudioRoomService();
    return _card(
      child: StreamBuilder<bool>(
        stream: svc.livePushEnabled(me, widget.groupId),
        builder: (context, snap) {
          final on = snap.data ?? true;
          return AudioRoomSwitchRow(
            label: t.get('audio_room_push_setting'),
            value: on,
            onChanged: (v) async {
              try {
                await svc.setLivePushEnabled(me, widget.groupId, v);
              } catch (_) {
                _toast(t.get('audio_room_error'));
              }
            },
          );
        },
      ),
    );
  }

  bool _audioRoomToggling = false;

  /// Só o admin do app: libera ou trava a sala de áudio deste grupo.
  Widget _audioRoomGroupCard(AppTexts t) {
    final svc = AudioRoomService();
    return _card(
      child: StreamBuilder<bool>(
        stream: svc.groupEnabled(widget.groupId),
        builder: (context, snap) {
          final on = snap.data ?? false;
          return AudioRoomSwitchRow(
            label: t.get('audio_room_group_toggle'),
            value: on,
            onChanged: _audioRoomToggling
                ? null
                : (v) async {
                    setState(() => _audioRoomToggling = true);
                    try {
                      await svc.setGroupEnabled(widget.groupId, v);
                    } catch (_) {
                      _toast(t.get('audio_room_group_toggle_error'));
                    } finally {
                      if (mounted) setState(() => _audioRoomToggling = false);
                    }
                  },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTexts.current;
    final inviteLink = _groupCode.isEmpty ? '' : _buildInviteLink(_groupCode);

    final bio = (_groupData?['bio'] ?? '').toString().trim();
    final isPrivate = _groupData?['isPrivate'] == true;
    final joinPolicy = (_groupData?['joinPolicy'] ?? 'open').toString();

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          t.get('group_info'),
          style: const TextStyle(
            color: _text,
            fontWeight: FontWeight.w900,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: _text),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    _groupHeader(),
                    const SizedBox(height: 14),
                    _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  t.get('bio'),
                                  style: const TextStyle(
                                    color: _text,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              if (_isAdmin)
                                InkWell(
                                  onTap: _saving ? null : _editBio,
                                  child: Text(
                                    t.get('edit'),
                                    style: const TextStyle(
                                      color: _remdyBlue,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            bio.isEmpty ? '-' : bio,
                            style: const TextStyle(
                              color: _muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_isAdmin && joinPolicy == 'approval') ...[
                      _pendingRequestsCard(),
                      const SizedBox(height: 14),
                    ],
                    if (_isAdmin) ...[
                      _settingsCard(
                        t: t,
                        isPrivate: isPrivate,
                        joinPolicy: joinPolicy,
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_canModerate) ...[
                      _modBotCard(t),
                      const SizedBox(height: 14),
                    ],
                    if (_canModerate) ...[
                      _bannedUsersCard(),
                      const SizedBox(height: 14),
                    ],
                    if (_uid != null && AdminAccess.isAdmin) ...[
                      _audioRoomGroupCard(t),
                      const SizedBox(height: 14),
                    ],
                    if (_uid != null) ...[
                      _audioRoomPushCard(t),
                      const SizedBox(height: 14),
                    ],
                    _card(
                      child: Row(
                        children: [
                          const Icon(Icons.link_rounded,
                              color: _muted, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              inviteLink.isEmpty ? '--' : inviteLink,
                              style: const TextStyle(
                                color: _text,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          InkWell(
                            onTap: inviteLink.isEmpty
                                ? null
                                : () async {
                                    await Clipboard.setData(
                                        ClipboardData(text: inviteLink));
                                    _toast(t.get('group_code_copied'));
                                  },
                            child: Text(
                              t.get('copy'),
                              style: const TextStyle(
                                color: _remdyBlue,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          GroupInviteShareButton(
                            inviteLink: inviteLink,
                            onError: () => _toast(AppTexts.t('group_share_error')),
                            child: Text(
                              t.get('share'),
                              style: const TextStyle(
                                color: _remdyBlue,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '${t.get('members')} ${_membersData.length}',
                      style: const TextStyle(
                        color: _text,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ..._membersData
                        .where(
                          (m) => !BlockVisibility.hidesUid(
                            (m['uid'] ?? '').toString(),
                            blocked: blockedUids,
                          ),
                        )
                        .map(_memberTile),
                    const SizedBox(height: 16),
                    _card(
                      child: Column(
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed:
                                  _saving || _isOwner ? null : () => _leaveGroup(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _remdyBlue,
                                side: const BorderSide(color: _border),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              icon: const Icon(Icons.logout_rounded),
                              label: Text(
                                t.get('leaveGroup'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => _leaveGroup(alsoHide: true),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _remdyBlue,
                                side: const BorderSide(color: _border),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              icon: const Icon(Icons.visibility_off_outlined),
                              label: Text(
                                t.get('group_leave_and_hide'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: TextButton.icon(
                              onPressed: _saving ? null : _hideGroupForMe,
                              icon: const Icon(Icons.remove_circle_outline),
                              label: Text(
                                t.get('group_hide_for_me'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          if (_isOwner) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _saving ? null : _deleteGroup,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFB91C1C),
                                  side: const BorderSide(
                                    color: Color(0xFFFECACA),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                icon: const Icon(Icons.delete_outline_rounded),
                                label: Text(
                                  t.get('deleteGroup'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (_saving)
                  Container(
                    color: Colors.black.withValues(alpha: 0.05),
                    child: const Center(
                      child: CircularProgressIndicator(),
                    ),
                  ),
              ],
            ),
    );
  }
}
