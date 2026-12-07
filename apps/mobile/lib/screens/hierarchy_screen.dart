import 'package:material_ui/material_ui.dart';
import '../core/nav_guard.dart';

import '../app/app_state.dart';
import '../ui/tinni_style.dart';
import 'wallet_detail_screens.dart';

/// Agency / BD / Host Phase 2 — Mine menu panels.
///
/// Everything shown here comes from the Worker (`/hierarchy/*`):
/// roles, targets, members, settlement balances and transfer history
/// are all computed server-side. The app never invents numbers.
/// BDs are assigned by the Owner (there is no self-apply for BD);
/// Hosts apply to an Agency and Agencies are created by the user.
class HierarchyScreen extends StatefulWidget {
  const HierarchyScreen({super.key, required this.state});

  final AppState state;

  @override
  State<HierarchyScreen> createState() => _HierarchyScreenState();
}

class _HierarchyScreenState extends State<HierarchyScreen> {
  final TextEditingController _agencyIdController = TextEditingController();
  Map<String, dynamic>? _roles;
  List<Map<String, dynamic>> _invites = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _agencyIdController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final roles = await state.backend.hierarchyRoles();
    final invites = await state.backend.hierarchyInvites();
    if (!mounted) return;
    setState(() {
      _roles = roles;
      _invites = invites;
      _loading = false;
      _error = roles == null ? 'Could not load your roles. Check your connection and retry.' : null;
    });
  }

  List<Map<String, dynamic>> get _rolesList {
    final raw = _roles?['roles'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  bool get _hasRole =>
      _rolesList.any((row) => _roleString(row['role']) == 'host') ||
      _rolesList.any((row) => _roleString(row['role']) == 'agency');

  bool get _isHost => _rolesList.any((row) => _roleString(row['role']) == 'host');

  bool get _isAgency => _rolesList.any((row) => _roleString(row['role']) == 'agency');

  bool get _isBd => _rolesList.any((row) => _roleString(row['role']) == 'bd');

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openPortal(String role) async {
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => HierarchyPortalScreen(state: state, role: role),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _respondInvite(Map<String, dynamic> invite, bool accept) async {
    final id = _string(invite['id']);
    if (id.isEmpty || _busy) return;
    setState(() => _busy = true);
    final result = await state.backend.hierarchyInviteRespond(
      inviteId: id,
      accept: accept,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not respond to the invitation.');
      return;
    }
    _showMessage(accept ? 'Invitation accepted.' : 'Invitation declined.');
    _load();
  }

  Future<void> _applyAsHost() async {
    final agencyId = _agencyIdController.text.trim();
    if (agencyId.isEmpty || _busy) return;
    setState(() => _busy = true);
    final result = await state.backend.hierarchyApply(agencyUserId: agencyId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not send the application.');
      return;
    }
    _agencyIdController.clear();
    _showMessage('Application sent. The Agency Owner will approve it.');
    _load();
  }

  Future<void> _createAgency() async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await state.backend.hierarchyAgencyCreate();
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not create your Agency.');
      return;
    }
    _showMessage('Your Agency is active. You are also its first Host.');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Agency & Host'),
        backgroundColor: const Color(0x66130A2A),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                children: [
                  if (_error != null)
                    _HierarchyCard(
                      child: Text(
                        _error!,
                        style: const TextStyle(color: TinniPalette.danger),
                      ),
                    ),
                  if (_rolesList.isNotEmpty) ...[
                    const _SectionTitle('Your roles'),
                    for (final row in _rolesList)
                      _HierarchyCard(
                        onTap: () => _openPortal(_roleString(row['role'])),
                        child: Row(
                          children: [
                            _RoleBadge(role: _roleString(row['role'])),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _roleLabel(_roleString(row['role'])),
                                    style: const TextStyle(
                                      color: TinniPalette.cream,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (_string(row['parent_user_id']).isNotEmpty)
                                    Text(
                                      'Under ID ${_string(row['parent_user_id'])}',
                                      style: const TextStyle(
                                        color: TinniPalette.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  if (row['agency_owner_host'] == true)
                                    const Text(
                                      'Agency Owner — also Host of your own Agency',
                                      style: TextStyle(
                                        color: TinniPalette.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: TinniPalette.muted,
                            ),
                          ],
                        ),
                      ),
                  ] else
                    const _HierarchyCard(
                      child: Text(
                        'You do not hold a Host, Agency or BD role yet. '
                        'Apply to an Agency below, or create your own Agency.',
                        style: TextStyle(color: TinniPalette.cream),
                      ),
                    ),
                  if (_invites.isNotEmpty) ...[
                    const _SectionTitle('Invitations'),
                    for (final invite in _invites)
                      _HierarchyCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_roleLabel(_roleString(invite['role']))} invitation',
                              style: const TextStyle(
                                color: TinniPalette.cream,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'From ${_string(invite['from_display_name']).isNotEmpty ? _string(invite['from_display_name']) : 'ID ${_string(invite['from_user_id'])}'}'
                              ' (ID ${_string(invite['from_user_id'])})',
                              style: const TextStyle(color: TinniPalette.muted),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _respondInvite(invite, true),
                                    child: const Text('Accept'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _respondInvite(invite, false),
                                    child: const Text('Decline'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (!_isHost) ...[
                    const _SectionTitle('Become a Host'),
                    _HierarchyCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Enter the Agency Owner ID you want to join. '
                            'The Owner approves your application.',
                            style: TextStyle(color: TinniPalette.muted),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _agencyIdController,
                            decoration: const InputDecoration(
                              labelText: 'Agency Owner ID',
                              hintText: 'e.g. 12345678',
                            ),
                          ),
                          const SizedBox(height: 10),
                          ElevatedButton(
                            onPressed: _busy ? null : _applyAsHost,
                            child: const Text('Apply to join Agency'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (!_isAgency) ...[
                    const _SectionTitle('Create your Agency'),
                    _HierarchyCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Create your own Agency and invite Hosts to it. '
                            'You earn a commission on your Hosts’ target '
                            'earnings, and you become a Host of your own Agency.',
                            style: TextStyle(color: TinniPalette.muted),
                          ),
                          const SizedBox(height: 10),
                          ElevatedButton(
                            onPressed: _busy ? null : _createAgency,
                            child: const Text('Create my Agency'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_hasRole && !_isBd)
                    const _HierarchyCard(
                      child: Text(
                        'BD roles are assigned by the Owner. If you are a BD, '
                        'your BD panel appears under “Your roles” above.',
                        style: TextStyle(color: TinniPalette.muted),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/// One role portal: targets, earnings, members, invites, applications
/// and settlement transfer — all numbers from the Worker.
class HierarchyPortalScreen extends StatefulWidget {
  const HierarchyPortalScreen({super.key, required this.state, required this.role});

  final AppState state;
  final String role;

  @override
  State<HierarchyPortalScreen> createState() => _HierarchyPortalScreenState();
}

class _HierarchyPortalScreenState extends State<HierarchyPortalScreen> {
  final TextEditingController _inviteController = TextEditingController();
  final TextEditingController _contactController = TextEditingController();
  Map<String, dynamic>? _portal;
  List<Map<String, dynamic>> _applications = const [];
  List<Map<String, dynamic>> _transfers = const [];
  bool _loading = true;
  bool _busy = false;
  bool _forceExitPopupShown = false;
  String? _error;

  AppState get state => widget.state;
  String get role => widget.role;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _inviteController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final portal = await state.backend.hierarchyPortal(role: role);
    List<Map<String, dynamic>> applications = const [];
    List<Map<String, dynamic>> transfers = const [];
    if (portal != null && portal['portal'] is Map) {
      if (role == 'agency') {
        applications = await state.backend.hierarchyApplications();
      }
      transfers = await state.backend.settlementTransfers(role: role);
    }
    if (!mounted) return;
    setState(() {
      _portal = portal == null ? null : Map<String, dynamic>.from(portal['portal'] as Map);
      _applications = applications;
      _transfers = transfers;
      _loading = false;
      _error = portal == null
          ? 'Could not load the portal. Check your connection and retry.'
          : _string(portal['error']).isNotEmpty
              ? _string(portal['error'])
              : null;
      if (_portal != null) {
        _contactController.text = _string(_portal!['contact']);
      }
    });
    // Leave-request flow (Correction 17): when the 2nd request is in and
    // force exit is available, the floating popup opens on this screen.
    if (role == 'host' && _forceExitAvailable && !_forceExitPopupShown) {
      _forceExitPopupShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showForceExitPopup();
      });
    }
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Map<String, dynamic> get _stats {
    final raw = _portal?['stats'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const <String, dynamic>{};
  }

  Map<String, dynamic> get _wallet {
    final raw = _portal?['wallet'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const <String, dynamic>{};
  }

  Map<String, dynamic> get _targets {
    final raw = _portal?['targets'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const <String, dynamic>{};
  }

  List<Map<String, dynamic>> get _members {
    final raw = _portal?['members'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  /// The Host's own pending leave request, if any (Correction 17).
  Map<String, dynamic>? get _leaveRequest {
    final raw = _portal?['leave_request'];
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  /// Pending leave requests from this Agency's Hosts (agency portal).
  List<Map<String, dynamic>> get _leaveRequests {
    final raw = _portal?['leave_requests'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  bool get _forceExitAvailable =>
      _leaveRequest != null &&
      _leaveRequest!['force_exit_available'] == true;

  /// Whole days left before the Agency Owner's 15-day window ends.
  int get _leaveDaysLeft =>
      _daysLeftFor(_int(_leaveRequest?['force_exit_available_at']));

  /// Agency-owner host removal (Correction 25): only on the UTC 1st
  /// or 16th — the same days as the H1/H2 target boundaries. The
  /// Host's own 2nd-request force exit has NO date restriction
  /// (Correction 26) — only the 15-day wait.
  bool get _isHostRemovalDay {
    final day = DateTime.now().toUtc().day;
    return day == 1 || day == 16;
  }

  /// This user's own ID (portal profile) — the agency owner is also a
  /// Host of their own Agency, but can never remove themself.
  String get _myUserId {
    final profile = _portal?['profile'];
    if (profile is! Map) return '';
    return _string(profile['user_id']);
  }

  int _daysLeftFor(int availableAtMs) {
    if (availableAtMs <= 0) return 0;
    final remaining = availableAtMs - DateTime.now().millisecondsSinceEpoch;
    if (remaining <= 0) return 0;
    return (remaining / 86400000).ceil();
  }

  bool get _isAgencyOwnerHost {
    final hierarchy = _portal?['hierarchy'];
    if (hierarchy is! Map) return false;
    final data = hierarchy['data'];
    return data is Map && data['agency_owner_host'] == true;
  }

  Future<void> _inviteMember() async {
    final targetId = _inviteController.text.trim();
    if (targetId.isEmpty || _busy) return;
    final inviteRole = role == 'bd' ? 'agency' : 'host';
    setState(() => _busy = true);
    final result = await state.backend.hierarchyInvite(
      targetUserId: targetId,
      role: inviteRole,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not send the invitation.');
      return;
    }
    _inviteController.clear();
    _showMessage('Invitation sent.');
    _load();
  }

  Future<void> _respondApplication(Map<String, dynamic> item, bool accept) async {
    final id = _string(item['id']);
    if (id.isEmpty || _busy) return;
    setState(() => _busy = true);
    final result = await state.backend.hierarchyApplicationRespond(
      applicationId: id,
      accept: accept,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not respond to the application.');
      return;
    }
    _showMessage(accept ? 'Application approved.' : 'Application rejected.');
    _load();
  }

  /// Remove a Host from the Agency (Correction 25): agency owner only,
  /// only on the 1st/16th (UTC). Confirm first; the server enforces
  /// the date and the own-agency scope. Settled earnings stay with
  /// the Host; no diamond exchange on removal.
  Future<void> _removeHost(Map<String, dynamic> member) async {
    final hostId = _string(member['user_id']);
    if (hostId.isEmpty || _busy) return;
    final confirmed = await NavGuard.showPopup<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove Host?'),
        content: Text(
          'Remove ${_string(member['display_name'])} (ID $hostId) from your Agency? '
          'Their settled earnings stay in their settlement balance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    final result = await state.backend.hierarchyRemoveHost(hostUserId: hostId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not remove the Host.');
      return;
    }
    _showMessage('Host removed from your Agency.');
    _load();
  }

  Future<void> _saveContact() async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await state.backend.hierarchyContact(
      role: role,
      contact: _contactController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not save contact info.');
      return;
    }
    _showMessage('Contact info saved.');
  }

  /// Leave flow (Correction 17): leave is request-based, NOT immediate.
  /// No request -> confirm + send the 1st request (Agency Owner gets 15
  /// days). 1st request pending + 15 days over -> confirm + send the 2nd
  /// request, then the force-exit popup opens. 2nd request pending ->
  /// the force-exit popup opens directly.
  Future<void> _leave() async {
    final request = _leaveRequest;
    final stage = _string(request?['stage']);
    if (_forceExitAvailable) {
      await _showForceExitPopup();
      return;
    }
    if (request != null && stage == 'first' && _leaveDaysLeft > 0) {
      _showMessage(
        'Leave request already sent. Your Agency owner has '
        '$_leaveDaysLeft days left to remove you.',
      );
      return;
    }
    final second = request != null && stage == 'first';
    final confirmed = await NavGuard.showPopup<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          second ? 'Send a second leave request?' : 'Request to leave your Agency?',
        ),
        content: Text(
          second
              ? '15 days have passed. Sending a second request lets you force exit: your total diamonds will be automatically exchanged.'
              : 'Your Agency owner will have 15 days to remove you. If they do not, you can send a second request and force exit. Your settled earnings stay in your settlement balance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (confirmed != true || _busy) return;
    setState(() => _busy = true);
    final result = await state.backend.hierarchyLeave();
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not send the leave request.');
      return;
    }
    final updated = result['leave_request'];
    if (updated is Map && updated['force_exit_available'] == true) {
      _showMessage('Second leave request sent.');
      await _load();
      if (mounted) await _showForceExitPopup();
      return;
    }
    _showMessage(
      second ? 'Second leave request sent.' : 'Leave request sent to your Agency owner.',
    );
    _load();
  }

  /// Force-exit popup (Correction 17 + 24 + 31/32/33): floating dialog.
  /// Bilingual (Correction 24) — English first, then the same in Hindi.
  /// Agree removes the Host; diamonds are NOT exchanged now — they stay
  /// on a 3-day hold (join a new Agency within 3 days to keep them,
  /// join after 3 days to auto-exchange them at 60%). Cancel does
  /// nothing - the Host stays in the Agency.
  Future<void> _showForceExitPopup() async {
    final diamonds = _int(_wallet['diamonds']);
    final agreed = await NavGuard.showPopup<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Forcefully exit'),
        content: Text(
          'Forcefully exit — your total diamonds will be on hold for 3 days, they will NOT be exchanged now.\n'
          'If you join a new Agency within 3 days, your diamonds will stay as they are. '
          'If you join after 3 days, all your diamonds will be automatically exchanged to coins when you join (60%: 5 diamonds = 3 coins).\n'
          'Forcefully exit karna chahte ho to aapke total diamonds 3 din tak hold par rahenge, abhi exchange nahi honge.\n'
          'Agar aap 3 din ke andar nayi Agency join kar lete hain to aapke diamonds waise hi rahenge. '
          'Agar aap 3 din ke baad join karte hain to join karte hi aapke saare diamonds automatic exchange ho jayenge (60%: 5 diamonds = 3 coins).\n'
          'Total diamonds: ${_formatCoins(diamonds)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Agree'),
          ),
        ],
      ),
    );
    if (agreed != true || _busy) return;
    setState(() => _busy = true);
    final result = await state.backend.hierarchyForceExit();
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null || result['ok'] != true) {
      _showMessage(_string(result?['error']).isNotEmpty
          ? _string(result?['error'])
          : 'Could not force exit.');
      return;
    }
    _showMessage(
      'Force exit complete. ${_formatCoins(_int(result['held_diamonds']))} '
      'diamonds are on hold for 3 days — join a new Agency within 3 days to keep them, '
      'or they will auto-exchange on joining after 3 days.',
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _showTransferDialog() async {
    final balanceCents = _int(_wallet['settlement_usd_cents']);
    final minCents = 300; // $3 minimum, all roles (Correction 14).
    if (balanceCents < minCents) {
      _showMessage(
        'You need at least ${_formatDollars(minCents)} to transfer.',
      );
      return;
    }
    final amountController = TextEditingController(
      text: (balanceCents / 100).toStringAsFixed(2),
    );
    final recipientController = TextEditingController();
    String recipientRole = 'coin_seller';
    String? dialogError;
    final confirmed = await NavGuard.showPopup<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Transfer settlement'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Balance: ${_formatDollars(balanceCents)}  •  '
                  'Minimum: ${_formatDollars(minCents)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount in dollars',
                    hintText: 'e.g. 3.00',
                    prefixIcon: Icon(Icons.attach_money_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: recipientController,
                  decoration: const InputDecoration(
                    labelText: 'Recipient user ID',
                    hintText: 'Coin seller or merchant ID',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButton<String>(
                  value: recipientRole,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                      value: 'coin_seller',
                      child: Text('Coin Seller'),
                    ),
                    DropdownMenuItem(
                      value: 'merchant',
                      child: Text('Merchant'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => recipientRole = value);
                    }
                  },
                ),
                if (dialogError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    dialogError!,
                    style: const TextStyle(color: TinniPalette.danger),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                final cents = ((double.tryParse(amountController.text.trim()) ?? 0) * 100).round();
                final recipientId = recipientController.text.trim();
                if (cents < minCents) {
                  setDialogState(() => dialogError =
                      'Minimum transfer is ${_formatDollars(minCents)}.');
                  return;
                }
                if (recipientId.isEmpty) {
                  setDialogState(() => dialogError = 'Enter a recipient user ID.');
                  return;
                }
                final result = await state.backend.settlementTransfer(
                  recipientUserId: recipientId,
                  usdCents: cents,
                  senderRole: role,
                  recipientRole: recipientRole,
                );
                if (!dialogContext.mounted) return;
                if (result == null || result['ok'] != true) {
                  setDialogState(() => dialogError =
                      _string(result?['error']).isNotEmpty
                          ? _string(result?['error'])
                          : 'Transfer failed.');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Transfer'),
            ),
          ],
        ),
      ),
    );
    amountController.dispose();
    recipientController.dispose();
    if (confirmed == true && mounted) {
      _showMessage('Settlement transferred.');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _portal?['profile'];
    final profileMap = profile is Map ? Map<String, dynamic>.from(profile) : const <String, dynamic>{};
    final parent = _portal?['parent'];
    final parentMap = parent is Map ? Map<String, dynamic>.from(parent) : const <String, dynamic>{};
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text('${_roleLabel(role)} Panel'),
        backgroundColor: const Color(0x66130A2A),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _portal == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _error ?? 'Portal unavailable.',
                      style: const TextStyle(color: TinniPalette.danger),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                    children: [
                      _HierarchyCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _string(profileMap['display_name']).isNotEmpty
                                  ? _string(profileMap['display_name'])
                                  : 'ID ${_string(profileMap['user_id'])}',
                              style: const TextStyle(
                                color: TinniPalette.cream,
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              'ID ${_string(profileMap['user_id'])}'
                              '${_string(profileMap['country_name']).isNotEmpty ? ' • ${_string(profileMap['country_name'])}' : ''}',
                              style: const TextStyle(color: TinniPalette.muted),
                            ),
                            if (parentMap.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                '${_roleLabel(_string(parentMap['role']))}: '
                                '${_string(parentMap['display_name'])} '
                                '(ID ${_string(parentMap['user_id'])})',
                                style: const TextStyle(color: TinniPalette.cream),
                              ),
                            ],
                          ],
                        ),
                      ),
                      _HierarchyCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Settlement balance',
                              style: TextStyle(
                                color: TinniPalette.cream,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _formatDollars(_wallet['settlement_usd_cents']),
                              style: const TextStyle(
                                color: TinniPalette.gold,
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              'Diamonds: ${_formatCoins(_wallet['diamonds'])} • '
                              'Withdrawable: ${_formatDollars(_wallet['withdrawable_usd_cents'])}',
                              style: const TextStyle(color: TinniPalette.muted),
                            ),
                            const SizedBox(height: 10),
                            ElevatedButton(
                              onPressed: _busy ? null : _showTransferDialog,
                              child: const Text('Transfer settlement'),
                            ),
                            // Diamond exchange (Mr. Wrong, 2026-12-07):
                            // exchange lives in the Host panel and only
                            // an active host can do it. Diamonds turn
                            // into coins at 50% (5 diamonds = 3 coins);
                            // the host's dollar balance is worked out
                            // from the diamond balance, so it drops to
                            // $0 once the diamonds are exchanged.
                            if (role == 'host') ...[
                              const SizedBox(height: 8),
                              OutlinedButton(
                                onPressed: () {
                                  NavGuard.push<void>(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          DiamondsWalletScreen(state: state),
                                    ),
                                  ).then((_) {
                                    if (mounted) _load();
                                  });
                                },
                                child: const Text('Exchange diamonds'),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Exchanging diamonds turns them into coins '
                                '(5 diamonds = 3 coins). Your diamond '
                                'dollars come from your diamond balance, '
                                'so they drop to \$0 once exchanged.',
                                style: TextStyle(color: TinniPalette.muted),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (role == 'host') _hostTargetCard(),
                      if (role == 'agency') _agencyStatsCard(),
                      if (role == 'bd') _bdStatsCard(),
                      if (_members.isNotEmpty) ...[
                        _SectionTitle(role == 'bd' ? 'Agencies' : 'Hosts'),
                        for (final member in _members)
                          _HierarchyCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _string(member['display_name']),
                                  style: const TextStyle(
                                    color: TinniPalette.cream,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'ID ${_string(member['user_id'])}'
                                  '${_int(member['host_count']) > 0 ? ' • ${_int(member['host_count'])} hosts' : ''}',
                                  style: const TextStyle(color: TinniPalette.muted),
                                ),
                                const SizedBox(height: 6),
                                _ProgressRow(
                                  label: 'Received',
                                  valueText:
                                      '${_formatCoins(member['received_coins'])} coins',
                                  progress: _double(member['target_progress_percent']) / 100,
                                ),
                                // Agency-owner host removal (Correction 25):
                                // only on the UTC 1st or 16th; never self.
                                if (role == 'agency' &&
                                    _string(member['user_id']) != _myUserId) ...[
                                  const SizedBox(height: 8),
                                  if (_isHostRemovalDay)
                                    OutlinedButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _removeHost(member),
                                      child: const Text('Remove from Agency'),
                                    )
                                  else
                                    const Text(
                                      'Hosts can only be removed on the 1st or 16th.',
                                      style: TextStyle(color: TinniPalette.muted),
                                    ),
                                ],
                              ],
                            ),
                          ),
                      ],
                      _SectionTitle(
                        role == 'bd' ? 'Invite Agency' : 'Invite Host',
                      ),
                      _HierarchyCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _inviteController,
                              decoration: InputDecoration(
                                labelText: role == 'bd'
                                    ? 'Agency Owner user ID'
                                    : 'User ID to invite as Host',
                              ),
                            ),
                            const SizedBox(height: 10),
                            ElevatedButton(
                              onPressed: _busy ? null : _inviteMember,
                              child: Text(
                                role == 'bd' ? 'Invite Agency' : 'Invite Host',
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (role == 'agency' && _applications.isNotEmpty) ...[
                        const _SectionTitle('Host applications'),
                        for (final item in _applications)
                          _HierarchyCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _string(item['display_name']),
                                  style: const TextStyle(
                                    color: TinniPalette.cream,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'ID ${_string(item['applicant_user_id'])}'
                                  '${_string(item['country_name']).isNotEmpty ? ' • ${_string(item['country_name'])}' : ''}',
                                  style: const TextStyle(color: TinniPalette.muted),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ElevatedButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _respondApplication(item, true),
                                        child: const Text('Approve'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _respondApplication(item, false),
                                        child: const Text('Reject'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                      // Leave requests (Correction 17): Hosts asking to
                      // leave. The Agency Owner removes Hosts from the
                      // Owner panel only - there is no in-app remove.
                      if (role == 'agency' && _leaveRequests.isNotEmpty) ...[
                        const _SectionTitle('Leave requests'),
                        for (final item in _leaveRequests)
                          _HierarchyCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _string(item['display_name']),
                                  style: const TextStyle(
                                    color: TinniPalette.cream,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'ID ${_string(item['user_id'])}'
                                  ' • ${_string(item['stage']) == 'second' ? 'Second request - can force exit' : '${_daysLeftFor(_int(item['force_exit_available_at']))} days left'}',
                                  style: const TextStyle(color: TinniPalette.muted),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Remove this Host from the Owner panel.',
                                  style: TextStyle(color: TinniPalette.muted),
                                ),
                              ],
                            ),
                          ),
                      ],
                      const _SectionTitle('Contact info'),
                      _HierarchyCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _contactController,
                              decoration: const InputDecoration(
                                labelText: 'Contact (shown to your Agency / BD)',
                                hintText: 'e.g. WhatsApp number',
                              ),
                            ),
                            const SizedBox(height: 10),
                            ElevatedButton(
                              onPressed: _busy ? null : _saveContact,
                              child: const Text('Save contact'),
                            ),
                          ],
                        ),
                      ),
                      if (_transfers.isNotEmpty) ...[
                        const _SectionTitle('Recent transfers'),
                        for (final transfer in _transfers.take(10))
                          _HierarchyCard(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'To ID ${_string(transfer['recipient_user_id'])}',
                                    style: const TextStyle(
                                      color: TinniPalette.cream,
                                    ),
                                  ),
                                ),
                                Text(
                                  _formatDollars(transfer['usd_cents']),
                                  style: const TextStyle(
                                    color: TinniPalette.gold,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                      if (role == 'host' && !_isAgencyOwnerHost) ...[
                        const SizedBox(height: 16),
                        // Leave (Correction 17): request-based. Button
                        // label follows the request state.
                        if (_leaveRequest == null)
                          OutlinedButton(
                            onPressed: _busy ? null : _leave,
                            child: const Text('Leave my Agency'),
                          )
                        else if (_forceExitAvailable)
                          OutlinedButton(
                            onPressed: _busy ? null : _leave,
                            child: const Text('Forcefully exit'),
                          )
                        else if (_leaveDaysLeft <= 0)
                          OutlinedButton(
                            onPressed: _busy ? null : _leave,
                            child: const Text('Send second leave request'),
                          )
                        else
                          Text(
                            'Leave request sent. Your Agency owner has '
                            '$_leaveDaysLeft days left to remove you.',
                            style: const TextStyle(color: TinniPalette.muted),
                          ),
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _hostTargetCard() {
    final received = _int(_stats['received_coins']);
    final target = _int(_stats['target_coins']);
    final progress = target > 0 ? (received / target).clamp(0.0, 1.0) : 0.0;
    return _HierarchyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Host target',
            style: TextStyle(
              color: TinniPalette.cream,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${_formatCoins(received)} / ${_formatCoins(target)} coins received',
            style: const TextStyle(color: TinniPalette.cream),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progress,
            backgroundColor: TinniPalette.panel2,
            color: TinniPalette.gold,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 6),
          Text(
            '${_formatPercent(_stats['target_progress_percent'])}% • '
            '${_formatCoins(_stats['target_remaining_coins'])} coins to go • '
            'Target reward ${_formatDollars((_double(_stats['target_usd']) * 100).round())} • '
            'Valid days: ${_int(_stats['valid_days'])} • '
            'Gift senders: ${_int(_stats['gift_senders'])}',
            style: const TextStyle(color: TinniPalette.muted),
          ),
          if (_stats['target_met'] == true)
            const Text(
              'Target reached — settlement is credited to your balance.',
              style: TextStyle(color: TinniStarIconPalette.mint),
            ),
        ],
      ),
    );
  }

  Widget _agencyStatsCard() {
    final received = _int(_stats['received_coins']);
    final combined = _int(_stats['combined_target_coins']);
    final progress =
        combined > 0 ? (received / combined).clamp(0.0, 1.0) : 0.0;
    return _HierarchyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_int(_stats['host_count'])} hosts • '
            '${_formatCoins(received)} / ${_formatCoins(combined)} coins combined',
            style: const TextStyle(
              color: TinniPalette.cream,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progress,
            backgroundColor: TinniPalette.panel2,
            color: TinniPalette.gold,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 6),
          Text(
            'Commission ${_formatPercent(_stats['commission_percent'])}% on '
            'host target earnings • Gift senders: ${_int(_stats['gift_senders'])}',
            style: const TextStyle(color: TinniPalette.muted),
          ),
        ],
      ),
    );
  }

  Widget _bdStatsCard() {
    final received = _int(_stats['received_coins']);
    final combined = _int(_stats['combined_target_coins']);
    final progress =
        combined > 0 ? (received / combined).clamp(0.0, 1.0) : 0.0;
    return _HierarchyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_int(_stats['agency_count'])} agencies • '
            '${_int(_stats['host_count'])} hosts • '
            '${_formatCoins(received)} / ${_formatCoins(combined)} coins combined',
            style: const TextStyle(
              color: TinniPalette.cream,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progress,
            backgroundColor: TinniPalette.panel2,
            color: TinniPalette.gold,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 6),
          Text(
            'Target 1: \$${_formatNumber(_targets['bd_target_1_usd'])} at '
            '${_formatPercent(_targets['bd_target_1_percent'])}% • '
            'Target 2: \$${_formatNumber(_targets['bd_target_2_usd'])} at '
            '${_formatPercent(_targets['bd_target_2_percent'])}%',
            style: const TextStyle(color: TinniPalette.muted),
          ),
        ],
      ),
    );
  }
}

class _HierarchyCard extends StatelessWidget {
  const _HierarchyCard({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: TinniPalette.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: TinniPalette.panel2),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      child: Text(
        text,
        style: const TextStyle(
          color: TinniPalette.cream,
          fontSize: 15,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _RoleBadge extends StatelessWidget {
  const _RoleBadge({required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: TinniPalette.gold.withValues(alpha: .2),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: TinniPalette.gold.withValues(alpha: .6)),
      ),
      child: Text(
        _roleLabel(role),
        style: const TextStyle(
          color: TinniPalette.gold,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.label,
    required this.valueText,
    required this.progress,
  });

  final String label;
  final String valueText;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: const TextStyle(color: TinniPalette.muted)),
            const Spacer(),
            Text(
              valueText,
              style: const TextStyle(
                color: TinniPalette.cream,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: progress.clamp(0.0, 1.0),
          backgroundColor: TinniPalette.panel2,
          color: TinniPalette.gold,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
      ],
    );
  }
}

String _roleString(Object? raw) => (raw ?? '').toString().trim().toLowerCase();

String _string(Object? raw) => (raw ?? '').toString();

String _roleLabel(String role) => switch (role) {
  'host' => 'Host',
  'agency' => 'Agency',
  'bd' => 'BD',
  _ => 'Role',
};

int _int(Object? raw) => int.tryParse(raw?.toString() ?? '') ?? 0;

double _double(Object? raw) => double.tryParse(raw?.toString() ?? '') ?? 0;

String _formatCoins(Object? raw) {
  final value = _int(raw);
  final digits = value.abs().toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return '${value < 0 ? '-' : ''}${out.toString()}';
}

String _formatDollars(Object? rawCents) {
  final cents = _int(rawCents);
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  return '$sign\$${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

String _formatPercent(Object? raw) {
  final value = _double(raw);
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(1);
}

String _formatNumber(Object? raw) {
  final value = _double(raw);
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(2);
}
