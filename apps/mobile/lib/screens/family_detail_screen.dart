// Family detail page (Tinni Star): a single scroll page, built with
// Tinni Star's own original purple+gold models. No Daily Tasks, no
// Lucky Wheel, no family coins — Tinni families earn EXP from gifts
// and games only. Animation effects are done in Flutter, with
// original art — no copied assets: the cover has a shine sweep.
// Sections, in order: cover hero (cover model + golden ring logo),
// family head + notice banner (banner model), level card (badge + EXP
// crystal models), stats, actions (Members / Room), Top
// Members, Members (search), Family Room.
import 'package:tinnistar/app/app_state.dart';
import '../core/nav_guard.dart';
import 'package:tinnistar/infra/backend_api.dart';
import 'package:material_ui/material_ui.dart';
import 'family_common.dart';
import 'family_members_screen.dart';
import 'family_monthly_ranking_screen.dart';
import 'room_screen.dart';

class FamilyDetailScreen extends StatefulWidget {
  const FamilyDetailScreen({
    super.key,
    required this.state,
    required this.familyId,
    this.backend,
  });

  final AppState state;
  final String familyId;

  /// Test seam: a fake backend. Defaults to [AppState.backend].
  final BackendApi? backend;

  @override
  State<FamilyDetailScreen> createState() => _FamilyDetailScreenState();
}

class _FamilyDetailScreenState extends State<FamilyDetailScreen>
    with TickerProviderStateMixin {
  BackendApi get _backend => widget.backend ?? widget.state.backend;

  bool _loading = true;
  Map<String, dynamic>? _detail;
  String? _error;

  // Cover shine sweep: a soft diagonal light that crosses the cover
  // once when the page loads. One-shot on purpose (not repeating): a
  // repeating ticker would keep scheduling frames forever, and the
  // render test's pumpAndSettle would never settle.
  late final AnimationController _shineController = AnimationController(
    duration: const Duration(milliseconds: 1600),
    vsync: this,
  );

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(
        () => _searchQuery = _searchController.text.trim().toLowerCase(),
      );
    });
    _load();
  }

  @override
  void dispose() {
    _shineController.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final detail = await _backend.familyDetail(familyId: widget.familyId);
    if (!mounted) return;
    if (detail == null || detail['ok'] != true) {
      setState(() {
        _loading = false;
        _error = 'Could not load this family';
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _loading = false;
    });
    // Cover shine sweep, once the page is on screen.
    _shineController.forward(from: 0);
  }

  Map<String, dynamic> get _family {
    final family = _detail?['family'];
    return family is Map ? Map<String, dynamic>.from(family) : const {};
  }

  bool get _isMember => _family['is_member'] == true;

  int _asInt(dynamic value) => int.tryParse(value?.toString() ?? '') ?? 0;

  String _formatNumber(num value) {
    final v = value.toDouble();
    if (v >= 1000000000) return '${(v / 1000000000).toStringAsFixed(2)}B';
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(2)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(2)}K';
    return v.toStringAsFixed(v == v.truncateToDouble() ? 0 : 2);
  }

  String _lastSeenLabel(int lastSeenAt) {
    if (lastSeenAt <= 0) return 'Never logged in';
    final diff = DateTime.now().millisecondsSinceEpoch - lastSeenAt;
    if (diff < 86400000) return 'Today';
    final days = diff ~/ 86400000;
    return days == 1 ? '1 day ago' : '$days days ago';
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _join() async {
    final result = await _backend.requestFamilyJoin(
      userId: widget.state.userId,
      familyId: widget.familyId,
    );
    if (!mounted) return;
    if (result.joined) {
      _showMessage('Joined the family!');
      await _load();
    } else if (result.ok) {
      _showMessage('Join request sent');
      await _load();
    } else {
      _showMessage('Could not send the join request');
    }
  }

  void _openMonthlyRanking() {
    NavGuard.push(
      context,
      MaterialPageRoute(
        builder: (_) => FamilyMonthlyRankingScreen(
          state: widget.state,
          familyId: widget.familyId,
          backend: widget.backend,
        ),
      ),
    );
  }

  void _openRoom(Map<String, dynamic> room) {
    final roomId = room['id']?.toString() ?? '';
    if (roomId.isEmpty) return;
    // The minimized room itself: resume it, never open a second copy.
    if (widget.state.resumeMinimizedRoomIfSame(roomId)) return;
    NavGuard.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoomScreen(
          state: widget.state,
          room: RoomSummary(
            id: roomId,
            name: room['name']?.toString() ?? 'Family room',
            ownerName: _family['leader_name']?.toString() ?? '',
            ownerUserId: room['owner_user_id']?.toString() ?? '',
            online: _asInt(room['live_count']),
            seatCount: _asInt(room['seat_count']) == 0
                ? 12
                : _asInt(room['seat_count']),
          ),
        ),
      ),
    );
  }

  // Member list tap (Mr. Wrong, 2026-11-24): tapping the "N members"
  // section opens the full members page, like in the reference video.
  // The members page also carries everything the Management page has
  // (admin controls, join requests, Leave Family), so it gets the
  // viewer's role and the pending requests from this detail snapshot.
  void _openMembers(List<Map<String, dynamic>> members) {
    final requests = _detail?['join_requests'];
    NavGuard.push(
      context,
      MaterialPageRoute(
        builder: (_) => FamilyMembersScreen(
          state: widget.state,
          familyId: widget.familyId,
          familyName: _family['name']?.toString() ?? 'Family',
          members: members,
          myRole: _family['my_role']?.toString(),
          joinRequests: requests is List
              ? requests
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList()
              : const [],
          family: _family,
          backend: widget.backend,
        ),
      ),
    ).then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final familyName = _family['name']?.toString() ?? 'Family';
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: familyAppBar(
        familyName,
        actions: [
          IconButton(
            key: const Key('family-detail-rules'),
            icon: const Icon(Icons.help_outline),
            tooltip: 'Family Rules',
            onPressed: () => openFamilyRules(context),
          ),
        ],
      ),
      body: FamilyBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFF2A2140)),
                ),
              )
            : _buildPage(),
      ),
    );
  }

  Widget _buildPage() {
    final family = _family;
    final experience = _asInt(family['experience']);
    final level = _asInt(family['level']);
    final nextExp = family['next_exp'];
    final nextExpValue = nextExp is num ? nextExp.toDouble() : null;
    final expProgress = nextExpValue == null || nextExpValue <= 0
        ? 1.0
        : (experience / nextExpValue).clamp(0.0, 1.0);
    final topMembers = _detail?['top_members'];
    final top = topMembers is Map
        ? Map<String, dynamic>.from(topMembers)
        : const <String, dynamic>{};
    final members = _detail?['members'];
    final memberList = members is List
        ? members.whereType<Map>().map(Map<String, dynamic>.from).toList()
        : const <Map<String, dynamic>>[];
    final filteredMembers = _searchQuery.isEmpty
        ? memberList
        : memberList
              .where(
                (m) => (m['display_name']?.toString() ?? '')
                    .toLowerCase()
                    .contains(_searchQuery),
              )
              .toList();
    final room = _detail?['room'];
    final roomMap = room is Map ? Map<String, dynamic>.from(room) : null;

    return SingleChildScrollView(
      controller: _scrollController,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCover(family, memberList),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHead(family, memberList),
                _buildLevelCard(
                  family,
                  level,
                  experience,
                  nextExpValue,
                  expProgress,
                ),
                _buildStats(family, level, memberList),
                _buildActions(memberList, roomMap),
                const FamilySectionTitle('Top members of the family'),
                Row(
                  children: [
                    for (final entry in <(String, String)>[
                      ('Charm Star', 'charm'),
                      ('Wealth Star', 'wealth'),
                      ('Active Star', 'active'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _TopMemberCard(
                            label: entry.$1,
                            member: top[entry.$2] is Map
                                ? Map<String, dynamic>.from(
                                    top[entry.$2] as Map,
                                  )
                                : null,
                            backend: _backend,
                            formatNumber: _formatNumber,
                          ),
                        ),
                      ),
                  ],
                ),
                _buildMembersCard(memberList, filteredMembers),
                if (roomMap != null) ...[
                  const FamilySectionTitle('Family room'),
                  _buildRoomCard(roomMap),
                ],
                if (!_isMember) ...[
                  const SizedBox(height: 20),
                  Center(
                    child: FamilyGoldButton(
                      key: const Key('family-detail-join'),
                      label: 'Join',
                      onPressed: _join,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Cover hero: the original cover model (2:1, golden ring centred) with
  // the family logo sitting inside the ring, a ROOM LIVE chip, the family
  // ID, and the member avatars along the bottom — plus a shine sweep.
  Widget _buildCover(
    Map<String, dynamic> family,
    List<Map<String, dynamic>> memberList,
  ) {
    final room = _detail?['room'];
    final roomMap = room is Map ? Map<String, dynamic>.from(room) : null;
    final liveCount = _asInt(roomMap?['live_count']);
    final shownAvatars = memberList.take(5).toList();
    return SizedBox(
      height: 190,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset('assets/images/family_cover_new.webp', fit: BoxFit.cover),
          // Shine sweep animation.
          AnimatedBuilder(
            animation: _shineController,
            builder: (context, child) {
              final width = MediaQuery.of(context).size.width;
              final t = _shineController.value;
              final dx = (t * 1.8 - 0.4) * width;
              return ClipRect(
                child: Stack(
                  children: [
                    Positioned(
                      left: dx - 45,
                      top: -50,
                      bottom: -50,
                      width: 90,
                      child: Transform.rotate(
                        angle: 0.4,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.white.withOpacity(0),
                                Colors.white.withOpacity(0.16),
                                Colors.white.withOpacity(0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (liveCount > 0)
            Positioned(
              top: 10,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFE53935),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Text(
                      'ROOM LIVE',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Positioned(
            top: 10,
            right: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'ID: ${family['id']?.toString() ?? ''}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          // Family logo, centred inside the golden ring.
          Center(
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFFFD54A), width: 3),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black38,
                    blurRadius: 10,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: FamilyAvatar(
                backend: _backend,
                avatarKey: family['logo_key']?.toString() ?? '',
                size: 88,
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: Row(
              children: [
                SizedBox(
                  width: 110,
                  height: 28,
                  child: Stack(
                    children: [
                      for (var i = 0; i < shownAvatars.length; i++)
                        Positioned(
                          left: i * 20,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: FamilyAvatar(
                              backend: _backend,
                              avatarKey:
                                  shownAvatars[i]['avatar_key']?.toString() ??
                                  '',
                              size: 26,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  '${memberList.length} members',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Family head: name, rank/member/tag pills, and the notice on the
  // original banner model.
  Widget _buildHead(
    Map<String, dynamic> family,
    List<Map<String, dynamic>> memberList,
  ) {
    final notice = family['notice']?.toString() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          family['name']?.toString() ?? 'Family',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            color: Color(0xFF2A2140),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _pill(family['rank']?.toString() ?? '', const Color(0xFF7E57C2)),
            const SizedBox(width: 8),
            _pill('${memberList.length} Members', const Color(0xFFE8A91C)),
            const SizedBox(width: 8),
            _pill(family['tag']?.toString() ?? '', const Color(0xFF2A2140)),
          ],
        ),
        if (notice.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              image: const DecorationImage(
                image: AssetImage('assets/images/family_banner_new.webp'),
                fit: BoxFit.cover,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              notice,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _pill(String text, Color color) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  // Level card: the original level-badge model, Level N, rank, EXP bar
  // with the original EXP crystal model, and my contributed EXP.
  Widget _buildLevelCard(
    Map<String, dynamic> family,
    int level,
    int experience,
    double? nextExpValue,
    double expProgress,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FamilySectionTitle('Family level'),
        FamilyCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  'assets/images/family_level_badge.webp',
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Level $level',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF2A2140),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF7E57C2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            family['rank']?.toString() ?? '',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Text(
                          'Family EXP',
                          style: TextStyle(color: Color(0xFF7A7390)),
                        ),
                        const Spacer(),
                        Text(
                          nextExpValue == null
                              ? _formatNumber(experience)
                              : '${_formatNumber(experience)} / ${_formatNumber(nextExpValue)}',
                          style: const TextStyle(color: Color(0xFF7A7390)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: FamilyProgressBar(progress: expProgress),
                        ),
                        const SizedBox(width: 8),
                        Image.asset(
                          'assets/images/family_exp_crystal.webp',
                          width: 34,
                          height: 34,
                          fit: BoxFit.cover,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Experience I contributed: ${_formatNumber(_asInt(family['my_contributed_exp']))}',
                      style: const TextStyle(color: Color(0xFF4A4458)),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        key: const Key('family-detail-monthly-ranking'),
                        onPressed: _openMonthlyRanking,
                        child: const Text('Ranking of the Month >'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStats(
    Map<String, dynamic> family,
    int level,
    List<Map<String, dynamic>> memberList,
  ) {
    Widget stat(String value, String label) => Expanded(
      child: FamilyCard(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: Color(0xFF2A2140),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF7A7390)),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          stat('${memberList.length}', 'Members'),
          const SizedBox(width: 8),
          stat('Lv.$level', 'Family Level'),
          const SizedBox(width: 8),
          stat(family['rank']?.toString() ?? '-', 'Rank'),
        ],
      ),
    );
  }

  // Action buttons: Members (full members page), Family Room.
  Widget _buildActions(
    List<Map<String, dynamic>> memberList,
    Map<String, dynamic>? roomMap,
  ) {
    Widget action({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
    }) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: FilledButton.icon(
          key: key,
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(
            label,
            style: const TextStyle(fontSize: 12),
            textAlign: TextAlign.center,
          ),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          action(
            key: const Key('family-detail-goto-members'),
            icon: Icons.group,
            label: 'Members',
            onPressed: () => _openMembers(memberList),
          ),
          action(
            key: const Key('family-detail-goto-room'),
            icon: Icons.meeting_room,
            label: 'Family Room',
            onPressed: roomMap == null ? null : () => _openRoom(roomMap),
          ),
        ],
      ),
    );
  }

  Widget _buildMembersCard(
    List<Map<String, dynamic>> memberList,
    List<Map<String, dynamic>> filteredMembers,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FamilySectionTitle('Member list'),
        FamilyCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                key: const Key('family-detail-member-list'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openMembers(memberList),
                child: Row(
                  children: [
                    Text(
                      '${memberList.length} members',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF2A2140),
                      ),
                    ),
                    const Spacer(),
                    const Icon(Icons.chevron_right, color: Color(0xFF7A7390)),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('family-detail-member-search'),
                controller: _searchController,
                decoration: const InputDecoration(
                  hintText: 'Search members...',
                  prefixIcon: Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (filteredMembers.isEmpty)
                const Text(
                  'No members found',
                  style: TextStyle(color: Color(0xFF7A7390)),
                )
              else
                Column(
                  children: [
                    for (final member in filteredMembers)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            FamilyAvatar(
                              backend: _backend,
                              avatarKey: member['avatar_key']?.toString() ?? '',
                              size: 40,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    member['display_name']?.toString() ?? '',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF2A2140),
                                    ),
                                  ),
                                  Text(
                                    '${member['role']?.toString() ?? 'member'} • ${_lastSeenLabel(_asInt(member['last_seen_at']))}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF7A7390),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              'Coins: ${_formatNumber(_asInt(member['received_coins']))}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF7A7390),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRoomCard(Map<String, dynamic> roomMap) {
    return FamilyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 64,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              image: const DecorationImage(
                image: AssetImage('assets/images/family_banner_new.webp'),
                fit: BoxFit.cover,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              roomMap['name']?.toString() ?? 'Family room',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${_asInt(roomMap['live_count'])} in room',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF7A7390)),
          ),
          const SizedBox(height: 10),
          Center(
            child: FamilyGoldButton(
              key: const Key('family-detail-room'),
              label: 'Enter Family Room',
              onPressed: () => _openRoom(roomMap),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopMemberCard extends StatelessWidget {
  const _TopMemberCard({
    required this.label,
    required this.member,
    required this.backend,
    required this.formatNumber,
  });

  final String label;
  final Map<String, dynamic>? member;
  final BackendApi backend;
  final String Function(num value) formatNumber;

  @override
  Widget build(BuildContext context) => FamilyCard(
    padding: const EdgeInsets.all(10),
    child: Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: Color(0xFF7E57C2),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 8),
        if (member == null)
          const Text('No one yet', style: TextStyle(color: Color(0xFF7A7390)))
        else ...[
          FamilyAvatar(
            backend: backend,
            avatarKey: member?['avatar_key']?.toString() ?? '',
            size: 48,
          ),
          const SizedBox(height: 6),
          Text(
            member?['display_name']?.toString() ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            formatNumber(int.tryParse(member?['value']?.toString() ?? '') ?? 0),
            style: const TextStyle(color: Color(0xFF7A7390)),
          ),
        ],
      ],
    ),
  );
}
