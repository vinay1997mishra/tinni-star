// Family members page (Mr. Wrong, 2026-11-24): tapping the "N members"
// section on the Family Detail page opens this full members list, like
// in the reference video — leader first, then managers, then admins,
// then members, each with coins and last login. And everything the
// Management page has:
// admin controls (make/remove admin, remove member), join requests
// (approve/reject) and Leave Family — exactly as they are there.
import 'package:tinnistar/app/app_state.dart';
import '../core/nav_guard.dart';
import 'package:tinnistar/infra/backend_api.dart';
import 'package:tinnistar/infra/family_rules.dart';
import 'package:material_ui/material_ui.dart';
import 'family_common.dart';
import 'profile_screen.dart';

class FamilyMembersScreen extends StatefulWidget {
  const FamilyMembersScreen({
    super.key,
    required this.state,
    required this.familyId,
    required this.familyName,
    required this.members,
    this.myRole,
    this.joinRequests = const [],
    this.family,
    this.backend,
  });

  final AppState state;
  final String familyId;
  final String familyName;

  /// Snapshot from the Detail page (first paint); refreshed after actions.
  final List<Map<String, dynamic>> members;

  /// The viewer's role in this family ('leader' / 'manager' / 'admin' /
  /// 'member'), null when the viewer is not a member of this family.
  final String? myRole;

  /// Pending join requests (leader/admin only, from familyDetail).
  final List<Map<String, dynamic>> joinRequests;

  /// Family snapshot from the Detail page (level, role_counts,
  /// role_caps from the server); refreshed by [_reload]. Drives the
  /// "Managers n/N • Admins n/N" caps line (Stream 4).
  final Map<String, dynamic>? family;

  final BackendApi? backend;

  @override
  State<FamilyMembersScreen> createState() => _FamilyMembersScreenState();
}

class _FamilyMembersScreenState extends State<FamilyMembersScreen> {
  BackendApi get _backend => widget.backend ?? widget.state.backend;

  late List<Map<String, dynamic>> _members;
  late List<Map<String, dynamic>> _requests;
  late String? _myRole;
  late Map<String, dynamic> _family;

  @override
  void initState() {
    super.initState();
    _members = widget.members
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _sortMembers();
    _requests = widget.joinRequests
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _myRole = widget.myRole;
    _family = widget.family != null
        ? Map<String, dynamic>.from(widget.family!)
        : const <String, dynamic>{};
  }

  /// Role order leader -> manager -> admin -> member (same order the
  /// server returns in familyDetail, and the worker's FAMILY_ROLES).
  /// Sort is by role rank only (stable), so within a role the server
  /// order (received coins desc, then joined_at) is kept.
  static int _roleRank(String role) => switch (role) {
    'leader' => 0,
    'manager' => 1,
    'admin' => 2,
    _ => 3,
  };

  void _sortMembers() {
    _members.sort(
      (a, b) => _roleRank(a['role']?.toString() ?? 'member').compareTo(
        _roleRank(b['role']?.toString() ?? 'member'),
      ),
    );
  }

  bool get _canManage => _myRole == 'leader' || _myRole == 'admin';

  /// Manager changes are leader-only (audit fix 2026-12-06): only the
  /// family leader makes or removes a Manager — admins manage members
  /// and join requests, not roles above their own.
  bool get _canManageManager => _myRole == 'leader';

  int _asInt(dynamic value) => int.tryParse(value?.toString() ?? '') ?? 0;

  /// Live role counts + level caps for the caps line (Stream 4).
  /// Counts come from the server (`role_counts` in the family detail
  /// response); the fallback counts the loaded member list. Caps come
  /// from the server (`role_caps`); the fallback is the settled
  /// Dec-6 caps table for the family's level.
  Map<String, dynamic> get _roleCounts {
    final counts = _family['role_counts'];
    if (counts is Map) return Map<String, dynamic>.from(counts);
    var managers = 0;
    var admins = 0;
    for (final member in _members) {
      if (member['role']?.toString() == 'manager') managers++;
      if (member['role']?.toString() == 'admin') admins++;
    }
    return <String, dynamic>{'manager': managers, 'admin': admins};
  }

  ({int managers, int admins}) get _roleCaps {
    final caps = _family['role_caps'];
    if (caps is Map) {
      return (
        managers: _asInt(caps['managers']),
        admins: _asInt(caps['admins']),
      );
    }
    final level = _asInt(_family['level']);
    final table = familyRoleCaps(level == 0 ? 1 : level);
    return (managers: table.managers, admins: table.admins);
  }

  String get _capsLine {
    final counts = _roleCounts;
    final caps = _roleCaps;
    return 'Managers ${_asInt(counts['manager'])}/${caps.managers}'
        ' • Admins ${_asInt(counts['admin'])}/${caps.admins}';
  }

  // Same last-login text as the Family Management page ("Today",
  // "1 day ago", "Never logged in").
  String _lastLoginText(int lastSeenAt) {
    if (lastSeenAt <= 0) return 'Never logged in';
    final days = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(lastSeenAt))
        .inDays;
    if (days <= 0) return 'Today';
    if (days == 1) return '1 day ago';
    return '$days days ago';
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'leader':
        return 'Leader';
      case 'manager':
        return 'Manager';
      case 'admin':
        return 'Admin';
      default:
        return 'Member';
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // Members page (Mr. Wrong, 2026-11-24): tapping a member's DP opens
  // their ID (public profile) — the same screen the ranking rows open.
  // Family members see each other's real names/DPs here, so there is no
  // anonymous-row guard like the public rankings have.
  Future<void> _openMemberProfile(Map<String, dynamic> member) async {
    final userId = member['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PublicProfileScreen(
          state: widget.state,
          userId: userId,
        ),
      ),
    );
  }

  Future<void> _reload() async {
    final detail = await _backend.familyDetail(familyId: widget.familyId);
    if (!mounted || detail == null || detail['ok'] != true) return;
    final family = detail['family'];
    final members = detail['members'];
    final requests = detail['join_requests'];
    setState(() {
      if (members is List) {
        _members = members
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _sortMembers();
      }
      if (requests is List) {
        _requests = requests
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (family is Map) {
        _myRole = family['my_role']?.toString();
        _family = Map<String, dynamic>.from(family);
      }
    });
  }

  Future<void> _resolveRequest(
    Map<String, dynamic> request,
    bool approve,
  ) async {
    final ok = await _backend.resolveFamilyJoin(
      userId: widget.state.userId,
      targetUserId: request['user_id'].toString(),
      approve: approve,
    );
    if (!mounted) return;
    if (ok) {
      await _reload();
    } else {
      _showMessage('Could not update the join request');
    }
  }

  /// Sets a member's role via POST /api/family/set-role (audit fix
  /// 2026-12-06): role = admin | manager | member. The caller is gated
  /// by [_canManage]/[_canManageManager] at the menu, never trusted
  /// from the client alone — the server enforces the same roles.
  Future<void> _setRole(Map<String, dynamic> member, String role) async {
    final ok = await _backend.setFamilyRole(
      familyId: widget.familyId,
      userId: member['user_id'].toString(),
      role: role,
    );
    if (!mounted) return;
    if (ok) {
      await _reload();
    } else {
      _showMessage('Could not update role');
    }
  }

  Future<void> _setAdmin(Map<String, dynamic> member, bool admin) async {
    await _setRole(member, admin ? 'admin' : 'member');
  }

  Future<void> _removeMember(Map<String, dynamic> member) async {
    final ok = await _backend.removeFamilyMember(
      userId: widget.state.userId,
      targetUserId: member['user_id'].toString(),
    );
    if (!mounted) return;
    if (ok) {
      await _reload();
    } else {
      _showMessage('Could not remove member');
    }
  }

  Future<void> _leave() async {
    final ok = await _backend.leaveFamily(userId: widget.state.userId);
    if (!mounted) return;
    if (ok) {
      // Back to the Detail page, which refreshes itself on pop.
      Navigator.pop(context);
    } else {
      _showMessage('Could not leave the family');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: familyAppBar(widget.familyName),
      body: FamilyBackground(
        child: RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text(
                '${_members.length} members',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: Color(0xFF2A2140),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _capsLine,
                key: const Key('family-members-role-caps'),
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF7A7390),
                ),
              ),
              if (_canManage && _requests.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'Join requests',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: Color(0xFF2A2140),
                  ),
                ),
                const SizedBox(height: 8),
                for (final request in _requests)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FamilyCard(
                      child: Row(
                        children: [
                          FamilyAvatar(
                            backend: _backend,
                            avatarKey: request['avatar_key']?.toString() ?? '',
                            size: 48,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              request['display_name']?.toString() ??
                                  request['user_id'].toString(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF2A2140),
                              ),
                            ),
                          ),
                          IconButton(
                            key: Key(
                              'family-join-approve-${request['user_id']}',
                            ),
                            onPressed: () => _resolveRequest(request, true),
                            icon: const Icon(Icons.check_rounded),
                          ),
                          IconButton(
                            key: Key(
                              'family-join-reject-${request['user_id']}',
                            ),
                            onPressed: () => _resolveRequest(request, false),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              for (final member in _members)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FamilyCard(
                    child: Row(
                      children: [
                        GestureDetector(
                          key: Key(
                            'family-member-dp-${member['user_id']}',
                          ),
                          onTap: () => _openMemberProfile(member),
                          child: FamilyAvatar(
                            backend: _backend,
                            avatarKey: member['avatar_key']?.toString() ?? '',
                            size: 48,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                member['display_name']?.toString() ?? 'User',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF2A2140),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  _roleLabel(
                                    member['role']?.toString() ?? 'member',
                                  ),
                                  'Coins: ${formatFamilyCoins(_asInt(member['received_coins']))}',
                                  _lastLoginText(
                                    _asInt(member['last_seen_at']),
                                  ),
                                ].join(' • '),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF7A7390),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_canManage &&
                            member['user_id']?.toString() !=
                                widget.state.userId &&
                            member['role']?.toString() != 'leader')
                          PopupMenuButton<String>(
                            key: Key(
                              'family-member-menu-${member['user_id']}',
                            ),
                            onSelected: (action) async {
                              if (action == 'admin') {
                                await _setAdmin(
                                  member,
                                  member['role'] != 'admin',
                                );
                              } else if (action == 'manager') {
                                await _setRole(
                                  member,
                                  member['role'] == 'manager'
                                      ? 'member'
                                      : 'manager',
                                );
                              } else if (action == 'remove') {
                                await _removeMember(member);
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'admin',
                                child: Text(
                                  member['role'] == 'admin'
                                      ? 'Remove admin'
                                      : 'Make admin',
                                ),
                              ),
                              // Manager is leader-only (see
                              // _canManageManager): the item is not even
                              // offered to admins or members.
                              if (_canManageManager)
                                PopupMenuItem(
                                  value: 'manager',
                                  child: Text(
                                    member['role'] == 'manager'
                                        ? 'Remove manager'
                                        : 'Make manager',
                                  ),
                                ),
                              const PopupMenuItem(
                                value: 'remove',
                                child: Text('Remove member'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              if (_myRole != null && _myRole != 'leader') ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const Key('family-members-leave'),
                  onPressed: _leave,
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Leave Family'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
