import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../call/call_ringtone.dart';
import '../i18n/tinnistar_localization.dart';
import '../infra/backend_api.dart';
import '../infra/display_cache.dart';
import '../infra/live_socket.dart';
import '../infra/local_message_cache.dart';
import '../infra/session_token_store.dart';
import '../ui/tinni_style.dart';
import '../vip/vip_policy.dart';

class RoomSummary {
  const RoomSummary({
    required this.id,
    required this.name,
    required this.ownerName,
    required this.ownerUserId,
    required this.online,
    this.displayId,
    this.seatCount = 12,
    this.avatarKey,
    this.partyMode = 'Friends-making Party',
    this.roomMode = 'voice',
    this.vipOnlyLevel = 0,
    this.pinPosition,
    this.giftExp = 0,
    this.rocketLevel = 0,
    this.rocketLaunchedAt = 0,
  });

  final String id;
  final String? displayId;
  String get roomNumber =>
      displayId?.trim().isNotEmpty == true ? displayId!.trim() : id;
  final String name;
  final String ownerName;
  final String ownerUserId;
  final int online;
  final int seatCount;
  final String? avatarKey;
  final String partyMode;
  final String roomMode;

  /// VIP-only entry threshold: 0 = open to everyone, 1 = VIP1+,
  /// 5 = VIP5+ (Vinay, 2026-11-20).
  final int vipOnlyLevel;

  /// Owner Panel room pin (Mr. Wrong, 2026-12-12): fixed 1-based
  /// position in the Party room list, or null when not pinned.
  final int? pinPosition;

  /// Today's room gifting total from the server (`sending_exp`):
  /// normal gifts at full value, Lucky gifts at their 20% social
  /// value — the same total the room ranking uses.
  final int giftExp;

  /// Rocket boost priority among unpinned rooms (existing rule).
  final int rocketLevel;
  final int rocketLaunchedAt;

  /// Party/Discover visibility (Mr. Wrong, 2026-12-12): only a
  /// completely empty room is hidden, pinned or not. Ordinary users
  /// inside are enough to show the room; owner/admin presence is
  /// not required. (The Party grid already filtered online > 0
  /// before this; the shared helper keeps pin rooms on the same
  /// rule.)
  bool get showsInPartyList => online > 0;

  /// Unpinned rank score: gifting + people together. One online user
  /// counts 2000, matching the server's room_experience.
  int get partyScore => giftExp + online * 2000;
}

/// Shared Party/Discover room ordering (Mr. Wrong, 2026-12-12):
/// pinned rooms sit at their exact fixed number no matter how many
/// users or how much gifting they have; unpinned rooms fill the
/// remaining slots by gifting + online score (rocket boost first,
/// as before), or newest-first when [newest] is set. Completely
/// empty rooms are hidden. A pin number larger
/// than the number of listed rooms lands at the end.
List<RoomSummary> orderPartyRooms(
  Iterable<RoomSummary> rooms, {
  bool newest = false,
  bool applyPins = true,
}) {
  final visible = rooms.where((room) => room.showsInPartyList).toList();
  int compareUnpinned(RoomSummary a, RoomSummary b) {
    if (newest) return b.id.compareTo(a.id);
    final byRocket = b.rocketLevel.compareTo(a.rocketLevel);
    if (byRocket != 0) return byRocket;
    if (a.rocketLevel > 0 && b.rocketLevel > 0) {
      final byLaunch = b.rocketLaunchedAt.compareTo(a.rocketLaunchedAt);
      if (byLaunch != 0) return byLaunch;
    }
    final byScore = b.partyScore.compareTo(a.partyScore);
    if (byScore != 0) return byScore;
    final byOnline = b.online.compareTo(a.online);
    if (byOnline != 0) return byOnline;
    return b.id.compareTo(a.id);
  }

  if (!applyPins) {
    return visible..sort(compareUnpinned);
  }
  final pinnedByPosition = <int, RoomSummary>{};
  final rest = <RoomSummary>[];
  for (final room in visible) {
    final position = room.pinPosition;
    if (position != null && position >= 1) {
      pinnedByPosition[position] = room;
    } else {
      rest.add(room);
    }
  }
  rest.sort(compareUnpinned);
  final ordered = <RoomSummary>[];
  var restIndex = 0;
  for (var slot = 1; slot <= visible.length; slot++) {
    final pinned = pinnedByPosition.remove(slot);
    if (pinned != null) {
      ordered.add(pinned);
    } else if (restIndex < rest.length) {
      ordered.add(rest[restIndex++]);
    }
  }
  final beyond = pinnedByPosition.values.toList()
    ..sort((a, b) => (a.pinPosition ?? 0).compareTo(b.pinPosition ?? 0));
  return [...ordered, ...beyond];
}

class DirectMessage {
  const DirectMessage({
    required this.id,
    required this.name,
    required this.preview,
    this.unread = 0,
    this.muted = false,
    this.avatarKey,
    this.createdAt = 0,
  });

  /// One inbox row from GET /api/messages/inbox. The server is the
  /// source of truth for both the unread count and the muted flag —
  /// the count comes from unread direct_messages, the flag from the
  /// user's message-mute list, so no extra round-trip is needed.
  factory DirectMessage.fromRow(Map<String, dynamic> row) =>
      DirectMessage(
        id: row['id']?.toString() ?? '',
        name: row['name']?.toString() ?? 'User',
        preview: row['preview']?.toString() ?? '',
        unread: int.tryParse(row['unread']?.toString() ?? '') ?? 0,
        muted: row['muted'] == true ||
            row['muted'] == 1 ||
            row['muted']?.toString() == '1',
        avatarKey: row['avatar_key']?.toString(),
        createdAt: int.tryParse(row['created_at']?.toString() ?? '') ?? 0,
      );

  final String id;
  final String name;
  final String preview;
  final int unread;

  /// True when the user muted messages from this person (inbox
  /// long-press menu): messages still arrive, only the push is silent.
  final bool muted;
  final String? avatarKey;
  final int createdAt;
}

class AppState extends ChangeNotifier {
  AppState() {
    // Mid-session connectivity (full-app audit 2026-11-20): BackendApi
    // reports every transport failure/success, so backendConnected
    // flips the moment the network drops instead of only at login.
    // Guards flip only on change, so a healthy session never spams
    // listeners. _disposed keeps a late report from notifying a dead
    // state (tests create throwaway AppStates).
    BackendApi.onConnectivityChanged = (connected) {
      if (_disposed || backendConnected == connected) return;
      backendConnected = connected;
      notifyListeners();
    };
    // Old session rejected by the server: clear it and route to
    // Google login with a clear message (never a stuck session).
    BackendApi.onReloginRequired = () {
      if (_disposed || _reloginInFlight) return;
      _reloginInFlight = true;
      () async {
        try {
          if (isAuthenticated || sessionToken != null) await signOut();
          authError = 'Please sign in again with Google.';
          notifyListeners();
        } finally {
          _reloginInFlight = false;
        }
      }();
    };
  }

  bool _disposed = false;
  bool _reloginInFlight = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  // Persist the signed-in account so normal app restarts do not return to Login.
  static const String _sessionTokenKey = 'tinnistar.session_token';
  static const String _sessionProviderKey = 'tinnistar.session_provider';
  static const String _sessionUserIdKey = 'tinnistar.session_user_id';
  static const String _sessionDisplayNameKey = 'tinnistar.session_display_name';
  static const String _sessionDateOfBirthKey = 'tinnistar.session_date_of_birth';
  static const String _deviceKeyPref = 'tinnistar.device_key';

  final BackendApi backend = const BackendApi();

  /// In-flight room-list refresh (2026-12-14): overlapping refreshes
  /// share one request instead of stacking slow list calls.
  Future<void>? _roomsInFlight;

  /// DP/naam/settings ka permanent phone cache (app delete tak).
  final DisplayCache displayCache = DisplayCache();

  String userId = '91000001';
  String publicId = '9100001';
  String displayName = 'Tinni Star User';
  String userRole = 'user';
  /// Role-tag slug the owner assigned to this ID in the Owner Panel
  /// (e.g. 'coin-seller'), from the profile endpoint's `role_tag`.
  /// Null = no tag assigned; the tag shows only when this is set.
  String? userRoleTag;
  String? avatarKey;
  String? dateOfBirth;
  String countryCode = '';
  String countryName = '';
  String flagEmoji = '';
  String gender = '';
  String bio = '';
  int ageChangeCount = 0;
  int countryChangeCount = 0;
  int genderChangeCount = 0;
  int get ageChangesRemaining => (3 - ageChangeCount).clamp(0, 3).toInt();
  int get countryChangesRemaining => (3 - countryChangeCount).clamp(0, 3).toInt();
  int get genderChangesRemaining => (3 - genderChangeCount).clamp(0, 3).toInt();
  final ValueNotifier<String> languagePreference = ValueNotifier<String>('English');
  String? sessionToken;
  String? authProvider;
  bool backendConnected = false;
  bool isInitializing = true;
  bool isAuthenticated = false;
  // True only when a signed-in account is missing required profile fields.
  // Existing complete profiles proceed straight to HomeShell.
  bool needsProfileSetup = false;
  bool signingIn = false;
  bool googleSignInReady = false;
  bool _googleInitialized = false;
  bool _loginLanguageSelected = false;
  String? authError;
  String? _googleWebClientId;

  // Pending Google sign-up (permanent Google login fix, 2026-12-07):
  // when the server answers /api/session/google with profile_required
  // (HTTP 428), the Google account has no Tinni Star account yet. The
  // Google ID token is kept here so the profile form can finish the
  // sign-up by posting the profile together with the token. Until then
  // the login must NOT fail with a generic error — the profile form is
  // the designed path, not a failure.
  String? _pendingGoogleIdToken;
  String? _pendingGoogleEmail;
  String? _pendingGoogleDisplayName;
  String? _pendingGooglePhotoUrl;
  bool get hasPendingGoogleSignup =>
      _pendingGoogleIdToken != null && _pendingGoogleIdToken!.isNotEmpty;
  String? get pendingGoogleEmail => _pendingGoogleEmail;
  String? get pendingGoogleDisplayName => _pendingGoogleDisplayName;
  String? get pendingGooglePhotoUrl => _pendingGooglePhotoUrl;

  int coins = 0;
  // Diamonds start at 0, not a placeholder (2026-12-10): the Wallet
  // card showed a hardcoded 120 while the Diamonds page showed the
  // live 0, so the two never agreed until the wallet loaded.
  int diamonds = 0;

  // Pehla asal balance server se aaya ya nahi (2026-12-19): jab tak
  // nahi aaya, wallet par jhootha 0 nahi dikhega — '…' dikhega.
  // Cold start par coins/diamonds 0 se shuru hote hain aur asal
  // balance background fetch se aata hai; us beech ka 0 galat tha.
  bool walletLoaded = false;

  bool weeklySignInReady = false;
  bool weeklySignInLoading = false;
  bool weeklySignInClaimedToday = false;
  int weeklySignInDay = 1;
  int weeklySignInClaimedThrough = 0;
  int weeklySignInLastReward = 0;
  int weeklySignInLastClaimedDay = 0;
  String? weeklySignInError;
  int idLevel = 0;
  int idLevelExp = 0;
  int idLevelExpToNext = 10000;
  String? activeFrameId;
  String? activeFrameAssetKey;
  String? activeVehicleId;
  final Map<String, String> activeCosmetics = <String, String>{};

  String? activeCosmetic(String kind) => activeCosmetics[kind];
  int vipLevel = 0;
  double vipExpBalance = 0;
  int vipTotalReceivedCoins = 0;
  int vipFreeSayHiRemaining = VipPolicy.freeSayHiUses;
  int dailyRewardAmount = 0;
  bool dailyRewardClaimedToday = false;
  bool dailyRewardEligible = false;
  bool dailyRewardReady = false;
  int dailyRewardClaimedCoins = 0;
  bool dailyRewardLoading = false;
  // Welcome pack (Vinay, 2026-11-24): a new user's VIP1 trial grant
  // (source "welcome_pack", 15 days). Ready while the grant is the
  // effective level; seen is a per-user local flag so the pop-up
  // shows once, not on every app open during the 15 days.
  bool welcomePackReady = false;
  DateTime? welcomePackExpiresAt;
  bool welcomePackSeen = false;
  DateTime? vipActiveUntil;
  String? customVipId;
  String? vipError;
  final Map<String, bool> vipPreferences = <String, bool>{};
  bool get vipAnonymousEverywhere =>
      hasVipPrivilege('anonymous_everywhere') &&
      (vipPreferences['anonymous_everywhere'] ?? false);

  bool get vipIsActive =>
      vipLevel > 0 &&
      (vipActiveUntil == null || vipActiveUntil!.isAfter(DateTime.now()));

  bool hasVipPrivilege(String id) {
    if (!vipIsActive) return false;
    for (final privilege in VipPolicy.privileges) {
      if (privilege.id == id) return privilege.isUnlockedAt(vipLevel);
    }
    return false;
  }

  final List<Map<String, dynamic>> walletLedger = <Map<String, dynamic>>[];

  // Only server-confirmed rooms or the owner's cached room belong in live UI.
  // Starting with demo rooms can show fake people/rooms during network failures.
  final List<RoomSummary> rooms = <RoomSummary>[];

  /// Recent room ids (retest 3, 2026-12-10, F15): the list lives in
  /// shared state so EVERY room entry path — Party, Discover, search,
  /// creation — records the visit in the same place. The old list
  /// lived in `_RoomsHomeState`, which Discover could not reach, so
  /// Discover entries never landed in Recents. Capped at 4, newest
  /// first.
  final List<String> recentRoomIds = <String>[];

  void recordRecentRoom(String roomId) {
    final id = roomId.trim();
    if (id.isEmpty) return;
    recentRoomIds
      ..remove(id)
      ..insert(0, id);
    if (recentRoomIds.length > 4) {
      recentRoomIds.removeRange(4, recentRoomIds.length);
    }
  }

  RoomSummary? minimizedRoom;
  VoidCallback? minimizedRoomResume;
  Future<void> Function()? minimizedRoomClose;
  // Navigation-free teardown of the minimized room (poll stop, server
  // leave, voice disconnect, route removal). The bubble X path keeps
  // its own pop navigation; this one is for "entered another room".
  Future<void> Function({required bool sendServerLeave})?
  minimizedRoomCleanup;

  final List<DirectMessage> messages = <DirectMessage>[];

  // Call mute + ringtone (Vinay, 2026-11-21): mute all incoming calls,
  // mute calls from selected persons, pick the caller tune. The server
  // is the source of truth (survives reinstall); the ringtone choice
  // is also mirrored to SharedPreferences so the native FCM service
  // can play the selected tone while the app is closed.
  static const String callRingtonePrefKey = 'dvx.call.ringtone';
  bool callMuteAll = false;
  String callRingtoneId = defaultCallRingtoneId;
  final Set<String> mutedCallUserIds = <String>{};

  void showMinimizedRoom({
    required RoomSummary room,
    required VoidCallback onResume,
    required Future<void> Function() onClose,
    required Future<void> Function({required bool sendServerLeave}) onCleanup,
  }) {
    minimizedRoom = room;
    minimizedRoomResume = onResume;
    minimizedRoomClose = onClose;
    minimizedRoomCleanup = onCleanup;
    notifyListeners();
  }

  void clearMinimizedRoom({String? roomId}) {
    if (roomId != null && minimizedRoom?.id != roomId) return;
    minimizedRoom = null;
    minimizedRoomResume = null;
    minimizedRoomClose = null;
    minimizedRoomCleanup = null;
    notifyListeners();
  }

  /// Tapping the minimized room itself in any list resumes that same
  /// room screen (seat/voice untouched) instead of opening a second
  /// copy of it. Returns true when the tap was handled as a resume.
  bool resumeMinimizedRoomIfSame(String roomId) {
    if (minimizedRoom?.id != roomId || minimizedRoomResume == null) {
      return false;
    }
    minimizedRoomResume!.call();
    return true;
  }

  /// One ID, one room (Mr. Wrong, 2026-12-21): the moment entry into
  /// another room succeeds, the minimized room is exited completely
  /// (seat/presence/voice + floating circle). Called only after the
  /// new room's join succeeds, so a failed entry (wrong password,
  /// blocked, kicked) leaves the minimized room fully safe. When the
  /// new screen is the same room, only the old screen is torn down
  /// locally -- the server membership now belongs to the new screen,
  /// so no server leave is sent for it.
  /// Returns true when a minimized room was exited.
  Future<bool> leaveMinimizedRoomForOtherRoom(String enteringRoomId) async {
    final room = minimizedRoom;
    if (room == null) return false;
    final cleanup = minimizedRoomCleanup;
    if (cleanup == null) {
      clearMinimizedRoom(roomId: room.id);
      return true;
    }
    try {
      await cleanup(sendServerLeave: room.id != enteringRoomId)
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      // The cleanup keeps running in the background; the circle and
      // the old poll are already stopped synchronously inside it, so
      // the new room's voice must not wait on a slow leave call.
    }
    return true;
  }

  Future<void> initialize() async {
    isInitializing = true;
    authError = null;
    notifyListeners();

    try {
      await _ensureDeviceKey();
      final localPrefs = await SharedPreferences.getInstance();
      final savedLoginLanguage = localPrefs.getString('dvx.language')?.trim() ?? '';
      if (tinniStarIsSupportedLanguage(savedLoginLanguage)) {
        setLanguagePreference(savedLoginLanguage);
      }
      if (!backend.configured) {
        authError = 'Server is not configured.';
        return;
      }

      // A temporary profile/API failure must not abort the rest of startup or
      // replace the real Google sign-in error with a generic restore error.
      try {
        final restored = await _restorePersistedSession();
        if (restored) return;
      } catch (error) {
        BackendApi.sessionToken = null;
        debugPrint('Tinni Star persisted session could not be checked: $error');
      }

    } on GoogleSignInException catch (error) {
      authError = _googleSignInErrorMessage(error);
      debugPrint(
        'Tinni Star Google Sign-In initialization failed: '
        '${error.code} ${error.description ?? ''}',
      );
    } catch (error) {
      authError =
          'Could not connect to Tinni Star. Check your internet connection and try again.';
      debugPrint('Tinni Star startup/auth check failed: $error');
    } finally {
      isInitializing = false;
      notifyListeners();
    }
  }

  Future<void> _ensureDeviceKey() async {
    final prefs = await SharedPreferences.getInstance();
    var value = prefs.getString(_deviceKeyPref)?.trim() ?? '';
    if (value.isEmpty) {
      final random = Random.secure();
      final bytes = List<int>.generate(24, (_) => random.nextInt(256));
      value = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      await prefs.setString(_deviceKeyPref, value);
    }
    BackendApi.deviceKey = value;
  }

  Future<bool> _restorePersistedSession() async {
    final prefs = await SharedPreferences.getInstance();
    // Audit fix 2026-12-06 (§5.1 #3): the token lives in secure storage.
    // A token saved in plaintext SharedPreferences before this fix is
    // read ONCE, migrated into secure storage, and then deleted — the
    // plaintext copy never stays behind.
    var token = await SessionTokenStore.readToken() ?? '';
    if (token.isEmpty) {
      final legacy = prefs.getString(_sessionTokenKey)?.trim() ?? '';
      if (legacy.isNotEmpty) {
        token = legacy;
        if (await SessionTokenStore.writeToken(legacy)) {
          await prefs.remove(_sessionTokenKey);
        }
      }
    }
    final provider = prefs.getString(_sessionProviderKey)?.trim() ?? '';
    final savedUserId = prefs.getString(_sessionUserIdKey)?.trim() ?? '';
    if (savedUserId.isEmpty || provider.isEmpty) return false;

    // Phone cache se naam/DP turant dikhao; server fresh aakar
    // _applySession me overwrite kar dega. Offline par cache hi final.
    try {
      displayCache.bindSession(savedUserId);
      final cached = await displayCache.read('profile');
      final cachedName = cached?['displayName']?.toString().trim() ?? '';
      if (cachedName.isNotEmpty) displayName = cachedName;
      final cachedDp = cached?['dpMediaKey']?.toString().trim() ?? '';
      if (cachedDp.isNotEmpty) avatarKey = cachedDp;
    } catch (_) {
      // Cache best-effort hai; session restore isse kabhi nahi rukta.
    }

    if (token.isNotEmpty) {
      BackendApi.sessionToken = token;
      // Speed (2026-12-15): saved session hai to app TURANT khulega --
      // phone cache (naam/DP/party list) se pehla frame, server verify
      // peeche. Pehle refreshSession ka network wait splash par atka
      // rakhta tha (cold start ~3.4s). Terminal error (ban/expired) par
      // background verify session saaf karke login par bhej dega;
      // offline/transient par cached session chalta rahega.
      sessionToken = token;
      authProvider = provider;
      userId = savedUserId;
      BackendApi.userId = savedUserId;
      final savedName = prefs.getString(_sessionDisplayNameKey)?.trim() ?? '';
      if (displayName == 'Tinni Star User' && savedName.isNotEmpty) {
        displayName = savedName;
      }
      dateOfBirth = prefs.getString(_sessionDateOfBirthKey);
      needsProfileSetup =
          prefs.getBool(_sessionNeedsProfileSetupKey) ??
          (dateOfBirth?.trim().isNotEmpty != true);
      backendConnected = true;
      isAuthenticated = true;
      await _loadCachedRooms();
      unawaited(_loadRemoteData().catchError((Object error) {
        debugPrint('Tinni Star background post-login refresh failed: $error');
      }));
      unawaited(_verifyRestoredSession(token, provider, savedUserId));
      return true;
    }
    await _clearPersistedSession();
    return false;
  }

  static const String _sessionNeedsProfileSetupKey =
      'tinnistar.session_needs_profile_setup';

  /// Background verify for the optimistic cold start above: refresh the
  /// session (7-day expiry never becomes a logout), fall back to the
  /// profile, and only a confirmed terminal error clears the login.
  Future<void> _verifyRestoredSession(
    String token,
    String provider,
    String savedUserId,
  ) async {
    try {
      final refreshed = await backend.refreshSession(token: token);
      final refreshedProvider =
          refreshed?['provider']?.toString().trim() ?? '';
      if (refreshed?['ok'] == true &&
          refreshed?['token'] is String &&
          refreshed?['user'] is Map) {
        await _applySession(
          <String, dynamic>{
            'token': refreshed!['token'],
            'user': Map<String, dynamic>.from(refreshed['user'] as Map),
          },
          provider: refreshedProvider.isNotEmpty ? refreshedProvider : provider,
          loadRemote: false,
        );
      }

      // If refresh is temporarily unreachable, an unexpired token may still
      // restore normally. Never erase the saved login for a network/API hiccup.
      final profile = await backend.userProfile(userId: savedUserId);
      final user = profile?['user'];
      if (profile?['ok'] == true && user is Map) {
        await _applySession(
          <String, dynamic>{
            'token': token,
            'user': Map<String, dynamic>.from(user),
          },
          provider: provider,
          loadRemote: false,
        );
      }

      final refreshError = refreshed?['error']?.toString().trim() ?? '';
      final profileError = profile?['error']?.toString().trim() ?? '';
      const terminalErrors = <String>{
        'user_not_found',
        'invalid_session',
        'session_expired',
        'session_relogin_required',
        'unauthorized',
        'forbidden',
        'user_banned',
        'user_suspended',
      };
      final refreshIsTerminal = terminalErrors.contains(refreshError);
      final profileIsTerminal = terminalErrors.contains(profileError);
      if (refreshed == null &&
          profile == null ||
          (!refreshIsTerminal && !profileIsTerminal)) {
        return; // transient: cached session chalta rahega
      }
      if (refreshError == 'session_relogin_required' ||
          profileError == 'session_relogin_required') {
        authError = 'Please sign in again with Google.';
      }
      // Only a confirmed invalid/revoked account or token is cleared.
      BackendApi.sessionToken = null;
      sessionToken = null;
      isAuthenticated = false;
      backendConnected = false;
      await _clearPersistedSession();
      notifyListeners();
    } catch (error) {
      // Transient verify failure: cached session stays, next launch
      // (or the relogin guard) settles it. Never logout on a hiccup.
      debugPrint('Tinni Star background session verify failed: $error');
    }
  }

  Future<void> _persistSession() async {
    final token = sessionToken?.trim() ?? '';
    final provider = authProvider?.trim() ?? '';
    if (token.isEmpty || provider.isEmpty || userId.trim().isEmpty) return;

    // Audit fix 2026-12-06 (§5.1 #3): the token goes to secure storage
    // only — the old plaintext SharedPreferences copy is removed, never
    // written again.
    await SessionTokenStore.writeToken(token);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionTokenKey);
    await prefs.setString(_sessionProviderKey, provider);
    await prefs.setString(_sessionUserIdKey, userId);
    await prefs.setString(_sessionDisplayNameKey, displayName);
    await prefs.setBool(_sessionNeedsProfileSetupKey, needsProfileSetup);
    final dob = dateOfBirth?.trim() ?? '';
    if (dob.isEmpty) {
      await prefs.remove(_sessionDateOfBirthKey);
    } else {
      await prefs.setString(_sessionDateOfBirthKey, dob);
    }
  }

  Future<void> _clearPersistedSession() async {
    await SessionTokenStore.deleteToken();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionTokenKey);
    await prefs.remove(_sessionProviderKey);
    await prefs.remove(_sessionUserIdKey);
    await prefs.remove(_sessionDisplayNameKey);
    await prefs.remove(_sessionDateOfBirthKey);
  }

  Future<bool> signInWithGoogle() async {
    if (signingIn) return false;
    signingIn = true;
    authError = null;
    notifyListeners();

    try {
      if (!await _ensureGoogleSignInInitialized()) {
        return false;
      }

      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        authError = 'Google Login is not supported on this device.';
        return false;
      }

      final account = await GoogleSignIn.instance.authenticate();
      return await _completeGoogleSignIn(account);
    } on GoogleSignInException catch (error) {
      authError = _googleSignInErrorMessage(error);
      debugPrint(
        'Tinni Star Google Sign-In failed: '
        '${error.code} ${error.description ?? ''}',
      );
      return false;
    } catch (error) {
      authError = 'Google Login failed. Please try again.';
      debugPrint('Tinni Star Google Sign-In failed: $error');
      return false;
    } finally {
      signingIn = false;
      notifyListeners();
    }
  }

  Future<bool> bindGoogleAccount() async {
    if (!isAuthenticated || signingIn) return false;
    signingIn = true;
    authError = null;
    notifyListeners();
    try {
      if (!await _ensureGoogleSignInInitialized()) return false;
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        authError = 'Google Login is not supported on this device.';
        return false;
      }
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        authError = 'Google did not return a valid sign-in token.';
        return false;
      }
      final result = await backend.bindGoogleIdentity(idToken: idToken);
      if (result?['ok'] != true) {
        final code = result?['error']?.toString();
        authError = switch (code) {
          'google_account_already_bound' =>
            'This Google account is already linked to another Tinni Star ID.',
          'user_already_bound_to_google' =>
            'This Tinni Star ID is already linked to another Google account.',
          'google_auth_not_configured' =>
            'Google Login is not available right now. Please try again later.',
          _ => 'Google account could not be linked.',
        };
        return false;
      }
      authProvider = 'google';
      // Server-fresh naam/DP/settings permanent phone cache me save.
    // Coins/diamond/ID cache me kabhi nahi jaate (allowlist + strip).
    try {
      displayCache.bindSession(userId);
      unawaited(
        displayCache
            .saveFromServer(<String, dynamic>{
              'displayName': displayName,
              'dpMediaKey': avatarKey,
              'bio': bio,
              'settings': <String, dynamic>{
                'language': languagePreference.value,
              },
            })
            .catchError((Object _) => <String, dynamic>{}),
      );
    } catch (_) {}
    await _persistSession();
      return true;
    } on GoogleSignInException catch (error) {
      authError = _googleSignInErrorMessage(error);
      return false;
    } catch (_) {
      authError = 'Google account could not be linked.';
      return false;
    } finally {
      signingIn = false;
      notifyListeners();
    }
  }

  Future<bool> _ensureGoogleSignInInitialized() async {
    if (_googleInitialized) {
      googleSignInReady = true;
      return true;
    }

    final config = await backend.googleAuthConfig();
    _googleWebClientId = config?['google_web_client_id']?.toString().trim();
    if (_googleWebClientId == null || _googleWebClientId!.isEmpty) {
      googleSignInReady = false;
      authError = 'Google Login is not available right now. Please try again later.';
      return false;
    }

    await GoogleSignIn.instance.initialize(
      serverClientId: _googleWebClientId,
    );
    _googleInitialized = true;
    googleSignInReady = true;
    return true;
  }

  String _googleSignInErrorMessage(GoogleSignInException error) {
    // User ko sirf saaf, generic message dikhega — kaccha technical
    // description kabhi screen par nahi jayega (wo sirf debug log me hai).
    return switch (error.code) {
      GoogleSignInExceptionCode.canceled =>
        'Google Login could not be completed. Please try again.',
      GoogleSignInExceptionCode.clientConfigurationError =>
        'Google Login is temporarily unavailable. Please try again later.',
      GoogleSignInExceptionCode.providerConfigurationError =>
        'Google Login is temporarily unavailable on this device.',
      GoogleSignInExceptionCode.interrupted =>
        'Google Login was interrupted. Please try again.',
      GoogleSignInExceptionCode.uiUnavailable =>
        'Google Login could not be opened. Please try again.',
      _ => 'Google Login failed. Please try again.',
    };
  }


  Future<bool> _completeGoogleSignIn(
    GoogleSignInAccount account, {
    bool notify = true,
  }) async {
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      authError = 'Google did not return a valid sign-in token.';
      if (notify) notifyListeners();
      return false;
    }

    final session = await backend.startGoogleSession(idToken: idToken);
    // No response at all (offline / timeout): say so plainly instead of
    // the misleading generic failure below.
    if (session == null) {
      authError =
          'Could not reach the login server. Check your connection and try again.';
      if (notify) notifyListeners();
      return false;
    }
    // New Google account (or a Google account not linked to any Tinni
    // Star ID yet): the server answers profile_required (HTTP 428) and
    // needs a profile before it can create the account. Keep the Google
    // token and show the profile setup form — this is the designed
    // sign-up path, not a login failure. (Permanent fix, 2026-12-07:
    // previously this fell through to _applySession with no token and
    // failed with the generic 'Login could not be completed.')
    if (session['profile_required'] == true) {
      _pendingGoogleIdToken = idToken;
      final googleInfo = session['google'];
      if (googleInfo is Map) {
        _pendingGoogleEmail = googleInfo['email']?.toString();
        _pendingGoogleDisplayName = googleInfo['display_name']?.toString();
        _pendingGooglePhotoUrl = googleInfo['photo_url']?.toString();
      }
      needsProfileSetup = true;
      authError = null;
      if (notify) notifyListeners();
      return true;
    }
    final backendError = session['error']?.toString().trim() ?? '';
    if (backendError.isNotEmpty) {
      debugPrint('Tinni Star Google session rejected: $backendError');
      authError = switch (backendError) {
        'session_secret_not_configured' =>
          'Login server setup is incomplete. Please try again after the server update.',
        'google_auth_not_configured' =>
          'Google Login is not available right now. Please try again later.',
        'invalid_google_audience' =>
          'Google Login configuration does not match this app build.',
        'invalid_google_token' =>
          'Google sign-in token was rejected. Please sign in again.',
        'google_identity_conflict' =>
          'This email ID is linked to a different Google account. Sign in with the original Google account.',
        'google_email_not_verified' =>
          'This Google account email is not verified.',
        'google_session_storage_failed' =>
          'Login storage is being repaired on the server. Please try again.',
        'google_session_policy_failed' =>
          'Login reached the server but account checks could not finish.',
        'google_session_token_failed' =>
          'Login reached the server but the session token could not be created.',
        'user_banned' =>
          'This account is banned.',
        'user_suspended' =>
          'This account is suspended.',
        _ => 'Google Login reached the server, but the session could not be created.',
      };
      if (notify) notifyListeners();
      return false;
    }
    return _applySession(session, provider: 'google', notify: notify);
  }

  Future<bool> _applySession(
    Map<String, dynamic>? session, {
    required String provider,
    bool notify = true,
    bool loadRemote = true,
  }) async {
    final token = session?['token']?.toString();
    final user = session?['user'];

    if (token == null || token.isEmpty || user is! Map) {
      authError = 'Login could not be completed.';
      backendConnected = false;
      isAuthenticated = false;
      if (notify) notifyListeners();
      return false;
    }

    sessionToken = token;
    BackendApi.sessionToken = token;
    authProvider = provider;
    backendConnected = true;
    isAuthenticated = true;
    // A Google sign-up that went through the profile form is finished:
    // the pending token is consumed and must not linger.
    _pendingGoogleIdToken = null;
    _pendingGoogleEmail = null;
    _pendingGoogleDisplayName = null;
    _pendingGooglePhotoUrl = null;

    // The Worker session user carries `id` (added 2026-12-10); older
    // sessions may only have `user_id` / `public_id` — read any of them,
    // so the app never keeps the placeholder ID for a real session
    // (that mismatch broke push registration: "Cannot register a push
    // token for another user").
    final incomingId = user['id']?.toString().trim() ??
        user['user_id']?.toString().trim() ??
        user['public_id']?.toString().trim() ??
        '';
    if (incomingId.isNotEmpty && incomingId != userId) {
      // Dusra user login: purane user ka balance ek pal bhi nahi
      // dikhega — wallet phir se load hone tak '…' rahega.
      coins = 0;
      diamonds = 0;
      walletLoaded = false;
      walletLedger.clear();
    }
    if (incomingId.isNotEmpty) userId = incomingId;
    BackendApi.userId = userId;
    final incomingPublicId = user['public_id']?.toString().trim() ?? '';
    if ((incomingPublicId.length == 7 || incomingPublicId.length == 8) &&
        int.tryParse(incomingPublicId) != null &&
        !incomingPublicId.startsWith('0')) {
      // Keep the stored value canonical so legacy room references still resolve.
      publicId = incomingPublicId;
    }
    displayName = user['display_name']?.toString() ?? displayName;
    userRole = user['role']?.toString() ?? userRole;
    userRoleTag = user['role_tag']?.toString();
    avatarKey = user['avatar_key']?.toString();
    dateOfBirth = user['date_of_birth']?.toString();
    countryCode = user['country_code']?.toString().trim() ?? '';
    countryName = user['country_name']?.toString().trim() ?? '';
    flagEmoji = user['flag_emoji']?.toString().trim() ?? '';
    gender = user['gender']?.toString().trim().toLowerCase() ?? '';
    bio = user['bio']?.toString().trim() ?? '';
    ageChangeCount =
        int.tryParse(user['age_change_count']?.toString() ?? '') ?? 0;
    countryChangeCount =
        int.tryParse(user['country_change_count']?.toString() ?? '') ?? 0;
    genderChangeCount =
        int.tryParse(user['gender_change_count']?.toString() ?? '') ?? 0;
    final preLoginLanguage =
        _loginLanguageSelected ? languagePreference.value.trim() : '';
    var restoredLanguage = preLoginLanguage.isNotEmpty
        ? preLoginLanguage
        : (user['language']?.toString().trim() ?? '');
    if (!tinniStarIsSupportedLanguage(restoredLanguage)) {
      restoredLanguage =
          (await SharedPreferences.getInstance()).getString('dvx.language') ??
              'English';
    }
    setLanguagePreference(restoredLanguage);
    if (preLoginLanguage.isNotEmpty) {
      _loginLanguageSelected = false;
      // Do not hold first login behind a preference-sync request.
      unawaited(() async {
        try {
          await backend.setUserLanguage(
            userId: userId,
            language: restoredLanguage,
          );
          await (await SharedPreferences.getInstance())
              .setString('dvx.language', restoredLanguage);
        } catch (error) {
          debugPrint('Tinni Star login language could not be synced: $error');
        }
      }());
    }
    if (dateOfBirth == null || dateOfBirth!.trim().isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      dateOfBirth = prefs.getString(_sessionDateOfBirthKey);
    }
    final profileSetupFlag = user['profile_setup_required'];
    final googleProfileSetupRequired = provider == 'google' &&
        (session?['needs_profile_setup'] == true ||
            profileSetupFlag == true ||
            profileSetupFlag == 1 ||
            profileSetupFlag?.toString() == '1');
    needsProfileSetup = provider == 'google'
        ? googleProfileSetupRequired
        : (dateOfBirth?.trim().isNotEmpty != true) ||
            countryCode.trim().isEmpty ||
            !const <String>{'male', 'female'}
                .contains(gender.trim().toLowerCase());
    final sessionCoins = int.tryParse(user['coins']?.toString() ?? '');
    final sessionDiamonds =
        int.tryParse(user['diamonds']?.toString() ?? '');
    if (sessionCoins != null) coins = sessionCoins;
    if (sessionDiamonds != null) diamonds = sessionDiamonds;
    if (sessionCoins != null || sessionDiamonds != null) {
      walletLoaded = true;
    }
    vipLevel = int.tryParse(user['vip_level']?.toString() ?? '') ?? vipLevel;
    welcomePackSeen =
        (await SharedPreferences.getInstance())
                .getBool('dvx.welcome_pack_seen_$userId') ??
            false;

    await _persistSession();
    // Enter the app as soon as authentication/profile checks succeed.
    // Wallet, rooms, VIP and inbox refresh in the background instead of
    // serially delaying the login transition.
    if (notify) notifyListeners();
    if (loadRemote) {
      unawaited(_loadRemoteData().catchError((Object error) {
        debugPrint('Tinni Star background post-login refresh failed: $error');
      }));
    }
    return true;
  }

  Future<void> _loadRemoteData() async {
    // These are optional dashboard resources. One failed endpoint must not
    // prevent the remaining functions from refreshing after login/reconnect.
    Future<void> loadOptional(
      String resource,
      Future<void> Function() operation,
    ) async {
      try {
        await operation();
      } catch (error) {
        debugPrint('Tinni Star $resource refresh failed: $error');
      }
    }

    // Rooms + wallet first, in parallel (2026-12-14 room-open fix):
    // the room list must not wait behind five sequential calls --
    // Mine/Party showed stale rooms and Create felt dead. Same
    // request count, no extra backend load.
    await Future.wait<void>([
      // Wallet notify ke saath (2026-12-19): balance aate hi dikhe,
      // rooms wali call ke khatam hone ka wait na kare — warna
      // pehli baar wallet par purana 0 atka rehta tha.
      loadOptional('wallet', () => refreshWallet()),
      loadOptional('rooms', () async {
        final remoteRooms = await backend.listRooms();
        if (remoteRooms != null) {
          await _replaceRoomsFromRemote(remoteRooms);
        }
      }),
    ]);
    notifyListeners();
    await Future.wait<void>([
      loadOptional('weekly sign-in', () => refreshWeeklySignIn(notify: false)),
      loadOptional('VIP', () => refreshVip(notify: false)),
      loadOptional('ID level', () => refreshIdLevel(notify: false)),
      loadOptional('cosmetics', () => refreshCosmetics(notify: false)),
      loadOptional('inbox', () => refreshInbox(notify: false)),
      loadOptional('call settings', () => refreshCallSettings(notify: false)),
    ]);
    notifyListeners();
  }

  Future<void> refreshRooms({bool notify = true}) async {
    // Permanent room-open fix (2026-12-14): no backendConnected gate
    // (one slow poll flips it false and rooms then never refresh --
    // the same stuck-flag bug fixed in the other app) and overlapping
    // refreshes share one in-flight request.
    final running = _roomsInFlight;
    if (running != null) {
      await running;
      if (notify) notifyListeners();
      return;
    }
    final future = _refreshRoomsOnce(notify: notify);
    _roomsInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_roomsInFlight, future)) _roomsInFlight = null;
    }
  }

  Future<void> _refreshRoomsOnce({bool notify = true}) async {
    final remoteRooms = await backend.listRooms();
    // Preserve the last successful list when the API fails or sends an
    // invalid payload. Only a valid rooms array (including a true empty
    // array) is allowed to replace the visible room state.
    if (remoteRooms != null) {
      await _replaceRoomsFromRemote(remoteRooms);
    }
    if (notify) notifyListeners();
  }

  Future<void> refreshInbox({bool notify = true}) async {
    if (!backendConnected) return;
    final remoteInbox = await backend.inbox(userId: userId);
    final latestFirst = remoteInbox
        .map(DirectMessage.fromRow)
        .toList(growable: false)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    messages
      ..clear()
      ..addAll(latestFirst);
    if (notify) notifyListeners();
  }

  Future<bool> setMessagePushNotificationsEnabled(bool enabled) async {
    if (!backendConnected || !isAuthenticated) return false;
    final ok = await backend.setMessagePushEnabled(
      userId: userId,
      enabled: enabled,
    );
    notifyListeners();
    return ok;
  }

  // Call mute + ringtone (Vinay, 2026-11-21).
  void _applyCallMuteSettings(Map<String, dynamic> value) {
    callMuteAll = value['mute_all'] == true;
    callRingtoneId =
        callRingtoneForId(value['ringtone']?.toString() ?? defaultCallRingtoneId).id;
    final muted = value['muted_user_ids'];
    mutedCallUserIds
      ..clear()
      ..addAll(
        muted is List
            ? muted.map((e) => e.toString()).where((e) => e.isNotEmpty)
            : const <String>[],
      );
  }

  Future<void> refreshCallSettings({bool notify = true}) async {
    if (!backendConnected || !isAuthenticated) return;
    // Local mirror first so the ringtone is available instantly even
    // before the server round-trip finishes.
    final prefs = await SharedPreferences.getInstance();
    final localRingtone = prefs.getString(callRingtonePrefKey);
    if (localRingtone != null && localRingtone.isNotEmpty) {
      callRingtoneId = callRingtoneForId(localRingtone).id;
    }
    final value = await backend.callMuteSettings(userId: userId);
    if (value?['ok'] != true) {
      if (notify) notifyListeners();
      return;
    }
    _applyCallMuteSettings(value!);
    await prefs.setString(callRingtonePrefKey, callRingtoneId);
    if (notify) notifyListeners();
  }

  Future<bool> setCallMuteAll(bool value) async {
    if (!backendConnected || !isAuthenticated) return false;
    final saved = await backend.setCallMuteSettings(userId: userId, muteAll: value);
    if (saved?['ok'] != true) return false;
    _applyCallMuteSettings(saved!);
    notifyListeners();
    return true;
  }

  Future<bool> setCallRingtone(String ringtoneId) async {
    if (!backendConnected || !isAuthenticated) return false;
    final saved =
        await backend.setCallMuteSettings(userId: userId, ringtone: ringtoneId);
    if (saved?['ok'] != true) return false;
    _applyCallMuteSettings(saved!);
    await (await SharedPreferences.getInstance())
        .setString(callRingtonePrefKey, callRingtoneId);
    notifyListeners();
    return true;
  }

  Future<bool> muteCallUser(String otherUserId) async {
    if (!backendConnected || !isAuthenticated) return false;
    final saved = await backend.muteCallUser(userId: userId, mutedUserId: otherUserId);
    if (saved?['ok'] != true) return false;
    _applyCallMuteSettings(saved!);
    notifyListeners();
    return true;
  }

  Future<bool> unmuteCallUser(String otherUserId) async {
    if (!backendConnected || !isAuthenticated) return false;
    final saved =
        await backend.unmuteCallUser(userId: userId, mutedUserId: otherUserId);
    if (saved?['ok'] != true) return false;
    _applyCallMuteSettings(saved!);
    notifyListeners();
    return true;
  }

  // Inbox message mute + delete (Vinay, 2026-11-21). Muting one
  // person silences only that chat's push notifications — messages
  // still arrive. Deleting a conversation deletes all messages with
  // that person. Both are server-enforced; the inbox refreshes after
  // every change so the muted flag and unread counts stay true.
  Future<bool> muteMessageUser(String otherUserId) async {
    if (!backendConnected || !isAuthenticated) return false;
    final saved =
        await backend.muteMessageUser(userId: userId, mutedUserId: otherUserId);
    if (saved?['ok'] != true) return false;
    await refreshInbox(notify: false);
    notifyListeners();
    return true;
  }

  Future<bool> unmuteMessageUser(String otherUserId) async {
    if (!backendConnected || !isAuthenticated) return false;
    final saved = await backend.unmuteMessageUser(
        userId: userId, mutedUserId: otherUserId);
    if (saved?['ok'] != true) return false;
    await refreshInbox(notify: false);
    notifyListeners();
    return true;
  }

  Future<bool> deleteConversation(String otherUserId) async {
    if (!backendConnected || !isAuthenticated) return false;
    final saved = await backend.deleteConversation(
        userId: userId, otherUserId: otherUserId);
    if (saved?['ok'] != true) return false;
    messages.removeWhere((item) => item.id == otherUserId);
    // The conversation's local cache must go with it — otherwise the
    // deleted messages would resurrect from the cache on reopen
    // (Vinay, 2026-11-22: messages stay in the app, but a deleted
    // conversation stays deleted).
    await LocalMessageCache.clear(LocalMessageCache.dmKey(userId, otherUserId));
    await refreshInbox(notify: false);
    notifyListeners();
    return true;
  }

  Future<void> signOut() async {
    if (authProvider == 'google') {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }

    // Audit fix 2026-12-06 (§5.2 #15): close every live socket channel
    // on sign-out so no socket stays open under the old session.
    await LiveSocket.instance.disconnectAll();
    // Display cache delete NAHI hota — sirf access band; wahi user
    // wapas login kare to saved naam/DP turant milta hai.
    displayCache.unbindSession();
    await _clearPersistedSession();
    sessionToken = null;
    BackendApi.sessionToken = null;
    BackendApi.userId = null;
    authProvider = null;
    backendConnected = false;
    isAuthenticated = false;
    needsProfileSetup = false;
    authError = null;
    userId = '91000001';
    publicId = '9100001';
    displayName = 'Tinni Star User';
    userRole = 'user';
    userRoleTag = null;
    avatarKey = null;
    dateOfBirth = null;
    countryCode = '';
    countryName = '';
    flagEmoji = '';
    gender = '';
    bio = '';
    ageChangeCount = 0;
    countryChangeCount = 0;
    genderChangeCount = 0;
    languagePreference.value = 'English';
    messages.clear();
    rooms.clear();
    minimizedRoom = null;
    minimizedRoomResume = null;
    minimizedRoomClose = null;
    minimizedRoomCleanup = null;
    coins = 0;
    // Audit fix 2026-12-06 (§5.2 #13): sign-out resets diamonds to 0
    // like coins — the signed-out screen must not show a stale 120.
    diamonds = 0;
    walletLoaded = false;
    weeklySignInReady = false;
    weeklySignInLoading = false;
    weeklySignInClaimedToday = false;
    weeklySignInDay = 1;
    weeklySignInClaimedThrough = 0;
    weeklySignInLastReward = 0;
    weeklySignInLastClaimedDay = 0;
    weeklySignInError = null;
    idLevel = 0;
    idLevelExp = 0;
    idLevelExpToNext = 10000;
    vipLevel = 0;
    vipExpBalance = 0;
    vipTotalReceivedCoins = 0;
    activeFrameId = null;
    activeFrameAssetKey = null;
    activeVehicleId = null;
    activeCosmetics.clear();
    vipFreeSayHiRemaining = VipPolicy.freeSayHiUses;
    dailyRewardAmount = 0;
    dailyRewardClaimedToday = false;
    dailyRewardEligible = false;
    dailyRewardReady = false;
    dailyRewardClaimedCoins = 0;
    dailyRewardLoading = false;
    welcomePackReady = false;
    welcomePackExpiresAt = null;
    welcomePackSeen = false;
    vipActiveUntil = null;
    customVipId = null;
    vipError = null;
    vipPreferences.clear();
    walletLedger.clear();
    notifyListeners();
  }

  /// Apply a live wallet balance (Mr. Wrong, 2026-12-05). The server
  /// pushes coins/diamonds the instant they change (gift, bet, win,
  /// recharge) — this updates the balance without a wallet fetch.
  void applyWalletUpdate({int? coins, int? diamonds}) {
    var changed = false;
    if (coins != null && coins != this.coins) {
      this.coins = coins;
      changed = true;
    }
    if (diamonds != null && diamonds != this.diamonds) {
      this.diamonds = diamonds;
      changed = true;
    }
    if (coins != null || diamonds != null) walletLoaded = true;
    if (changed) notifyListeners();
  }

  /// Wallet jawab ko state me lagao (2026-12-19 root-cause fix):
  /// GCloud backend balance FLAT bhejta hai —
  /// `{ok, coins, diamonds, position, ...}` — nested `wallet`
  /// map nahi. Pehle sirf nested padha jata tha, isliye pehli
  /// baar balance 0 hi rehta tha aur sahi balance kisi aur
  /// raste (gift/game/live push) se aane par dikhta tha.
  /// Dono shape padho; asal balance mile tabhi walletLoaded.
  void applyWalletResponse(Map<String, dynamic>? value) {
    if (value == null) return;
    final nested = value['wallet'];
    final wallet = nested is Map
        ? Map<String, dynamic>.from(nested)
        : value;
    final parsedCoins = int.tryParse(
      (wallet['coins'] ?? wallet['coin_balance'] ?? wallet['normal'])
              ?.toString() ??
          '',
    );
    final parsedDiamonds =
        int.tryParse(wallet['diamonds']?.toString() ?? '');
    if (parsedCoins != null) coins = parsedCoins;
    if (parsedDiamonds != null) diamonds = parsedDiamonds;
    if (parsedCoins != null || parsedDiamonds != null) {
      walletLoaded = true;
    }
    userRole = wallet['role']?.toString() ?? userRole;
    vipLevel =
        int.tryParse(wallet['vip_level']?.toString() ?? '') ?? vipLevel;
  }

  Future<void>? _walletRefreshInFlight;

  Future<void> refreshWallet({bool notify = true}) {
    final running = _walletRefreshInFlight;
    if (running != null) return running;
    final job = _refreshWalletNow(notify: notify);
    _walletRefreshInFlight = job;
    return job.whenComplete(() {
      if (identical(_walletRefreshInFlight, job)) {
        _walletRefreshInFlight = null;
      }
    });
  }

  Future<void> _refreshWalletNow({bool notify = true}) async {
    if (!backendConnected) return;
    // Wallet + tags in parallel (was two sequential round-trips).
    final both = await Future.wait<dynamic>([
      backend.wallet(userId: userId),
      backend.userTags(userId: userId),
    ]);
    final value = both[0] as Map<String, dynamic>?;
    applyWalletResponse(value);
    // Role wallets (Owner Panel Tag/Position): the Coin Seller /
    // Merchant tab shows only while the position tag exists, and
    // never both at once — the server deletes the conflicting tag
    // on switch, so the tag list is the source of truth. When no
    // role tag exists the user is back to the Normal wallet only.
    // A failed tags read leaves the current role untouched.
    final tagsValue = both[1] as Map<String, dynamic>?;
    final tags = tagsValue?['tags'];
    if (tags is List) {
      userRole = _roleFromTags(tags);
    }
    final rows = value?['ledger'];
    if (rows is List) {
      walletLedger
        ..clear()
        ..addAll(
          rows
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row)),
        );
    }
    if (notify) notifyListeners();
  }

  // Coin Seller / Merchant position from the Owner Panel tags.
  // Tag names are normalized the same way the Worker does
  // ("Coin Seller" -> coinseller, "Merchant" / "marchant" ->
  // merchant). The first role tag wins — the server lists tags
  // newest first and never keeps both role tags at once — so the
  // two role tabs can never show together. Anything else is a
  // plain user with the Normal wallet only.
  String _roleFromTags(List tags) {
    for (final tag in tags.whereType<Map>()) {
      final name = (tag['name']?.toString() ?? '')
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '');
      if (name == 'coinseller') return 'coin_seller';
      if (name == 'merchant' || name == 'marchant') return 'merchant';
    }
    return 'user';
  }

  void _applyWeeklySignInStatus(Map<String, dynamic>? value) {
    if (value?['ok'] != true) {
      weeklySignInReady = false;
      weeklySignInError =
          value?['error']?.toString() ?? 'Weekly sign-in is unavailable.';
      return;
    }
    weeklySignInReady = true;
    weeklySignInError = null;
    weeklySignInDay =
        (int.tryParse(value?['current_day']?.toString() ?? '') ?? 1)
            .clamp(1, 7)
            .toInt();
    weeklySignInClaimedThrough =
        (int.tryParse(value?['claimed_through']?.toString() ?? '') ?? 0)
            .clamp(0, 7)
            .toInt();
    weeklySignInClaimedToday =
        value?['claimed_today'] == true ||
        value?['claimed_today']?.toString() == '1';
  }

  Future<void> refreshWeeklySignIn({bool notify = true}) async {
    if (!backendConnected || !isAuthenticated) {
      weeklySignInReady = false;
      if (notify) notifyListeners();
      return;
    }
    final value = await backend.weeklySignInStatus(userId: userId);
    _applyWeeklySignInStatus(value);
    if (notify) notifyListeners();
  }

  Future<bool> claimWeeklySignIn() async {
    if (!backendConnected ||
        !isAuthenticated ||
        weeklySignInLoading ||
        weeklySignInClaimedToday) {
      return false;
    }
    final requestedDay = weeklySignInDay;
    weeklySignInLoading = true;
    weeklySignInError = null;
    notifyListeners();
    try {
      final value = await backend.claimWeeklySignIn(userId: userId);
      if (value?['ok'] != true) {
        weeklySignInError = switch (value?['error']?.toString()) {
          'already_claimed_today' => 'Today\'s reward is already claimed.',
          _ => 'Weekly sign-in reward could not be claimed.',
        };
        return false;
      }
      weeklySignInLastReward =
          int.tryParse(value?['reward']?.toString() ?? '') ?? 0;
      weeklySignInLastClaimedDay =
          (int.tryParse(value?['receipt_day']?.toString() ?? '') ??
                  int.tryParse(value?['claimed_day']?.toString() ?? '') ??
                  requestedDay)
              .clamp(1, 7)
              .toInt();
      final balance =
          int.tryParse(value?['coin_balance']?.toString() ?? '');
      if (balance != null) coins = balance;
      _applyWeeklySignInStatus(value);
      await refreshWallet(notify: false);
      return true;
    } catch (_) {
      weeklySignInError = 'Weekly sign-in reward could not be claimed.';
      return false;
    } finally {
      weeklySignInLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshCosmetics({bool notify = true}) async {
    if (!backendConnected) return;
    final value = await backend.cosmetics(userId: userId);
    final rows = value?['owned'];
    final catalogRows = value?['items'];
    final catalogById = <String, Map<String, dynamic>>{};
    if (catalogRows is List) {
      for (final item in catalogRows.whereType<Map>()) {
        final map = Map<String, dynamic>.from(item);
        final id = map['id']?.toString() ?? '';
        if (id.isNotEmpty) catalogById[id] = map;
      }
    }
    if (rows is List) {
      activeFrameId = null;
      activeFrameAssetKey = null;
      activeVehicleId = null;
      activeCosmetics.clear();
      for (final row in rows.whereType<Map>()) {
        if (row['active'] != true && row['active']?.toString() != '1') {
          continue;
        }
        final kind = row['kind']?.toString() ?? '';
        final itemId = row['item_id']?.toString() ?? '';
        if (kind.isEmpty || itemId.isEmpty) continue;
        activeCosmetics[kind] = itemId;
        if (kind == 'frame') {
          activeFrameId = itemId;
          activeFrameAssetKey =
              catalogById[itemId]?['asset_key']?.toString().trim();
        }
        if (kind == 'vehicle') activeVehicleId = itemId;
      }
    }
    if (notify) notifyListeners();
  }

  Future<void> refreshVip({bool notify = true}) async {
    if (!backendConnected) return;
    final value = await backend.vipStatus(userId: userId);
    final vip = value?['vip'];
    if (vip is Map) {
      vipLevel = int.tryParse(vip['level']?.toString() ?? '') ?? vipLevel;
      vipExpBalance =
          double.tryParse(vip['exp_balance']?.toString() ?? '') ?? vipExpBalance;
      vipTotalReceivedCoins =
          int.tryParse(vip['total_received_coins']?.toString() ?? '') ??
              vipTotalReceivedCoins;
      final activeUntilMs =
          int.tryParse(vip['active_until']?.toString() ?? '');
      vipActiveUntil = activeUntilMs == null || activeUntilMs <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(activeUntilMs);
      // Welcome pack: the trial grant is the effective level only
      // while it is unexpired. A bought VIP level above the grant
      // hides it (grant_source is only present when the grant lifts
      // the level), so the pop-up never shows to a paying VIP.
      final grantExpiresMs =
          int.tryParse(vip['grant_expires_at']?.toString() ?? '');
      welcomePackReady = vip['grant_source']?.toString() ==
              'welcome_pack' &&
          grantExpiresMs != null &&
          grantExpiresMs > DateTime.now().millisecondsSinceEpoch;
      welcomePackExpiresAt = welcomePackReady
          ? DateTime.fromMillisecondsSinceEpoch(grantExpiresMs!)
          : null;
      customVipId = vip['custom_id']?.toString();
      final prefs = vip['preferences'];
      vipFreeSayHiRemaining = int.tryParse(vip['free_say_hi_remaining']?.toString() ?? '') ?? vipFreeSayHiRemaining;
      if (prefs is Map) {
        vipPreferences
          ..clear()
          ..addEntries(
            prefs.entries.map(
              (entry) => MapEntry(
                entry.key.toString(),
                entry.value == true ||
                    entry.value == 1 ||
                    entry.value.toString() == 'true',
              ),
            ),
          );
      }
    }
    await refreshDailyReward(notify: false);
    if (notify) notifyListeners();
  }

  /// Marks the welcome-pack pop-up as shown for this user, so it
  /// never appears again (the 15-day trial itself keeps running).
  Future<void> markWelcomePackSeen() async {
    welcomePackSeen = true;
    await (await SharedPreferences.getInstance())
        .setBool('dvx.welcome_pack_seen_$userId', true);
    notifyListeners();
  }

  void _applyDailyRewardStatus(Map<String, dynamic>? value) {
    if (value == null) return;
    dailyRewardEligible = value['eligible'] == true;
    dailyRewardAmount =
        int.tryParse(value['amount_coins']?.toString() ?? '') ?? 0;
    dailyRewardClaimedToday = value['claimed_today'] == true;
    dailyRewardClaimedCoins =
        int.tryParse(value['claimed_coins']?.toString() ?? '') ?? 0;
    dailyRewardReady = true;
  }

  Future<void> refreshDailyReward({bool notify = true}) async {
    if (!backendConnected || !isAuthenticated) {
      dailyRewardEligible = false;
      dailyRewardAmount = 0;
      dailyRewardClaimedToday = false;
      dailyRewardReady = false;
      dailyRewardClaimedCoins = 0;
      if (notify) notifyListeners();
      return;
    }
    final value = await backend.vipDailyRewardStatus(userId: userId);
    _applyDailyRewardStatus(value);
    if (notify) notifyListeners();
  }

  Future<bool> claimDailyReward() async {
    if (!backendConnected ||
        !isAuthenticated ||
        dailyRewardLoading ||
        dailyRewardClaimedToday ||
        !dailyRewardEligible) {
      return false;
    }
    dailyRewardLoading = true;
    vipError = null;
    notifyListeners();
    try {
      final value = await backend.claimVipDailyReward(userId: userId);
      if (value?['ok'] != true) {
        vipError = switch (value?['error']?.toString()) {
          'vip_daily_reward_locked' =>
            'Daily rewards unlock at VIP 5.',
          'vip_inactive' => 'Daily rewards need an active VIP.',
          _ => 'Daily reward could not be claimed.',
        };
        return false;
      }
      dailyRewardClaimedCoins =
          int.tryParse(value?['reward']?.toString() ?? '') ?? 0;
      final balance =
          int.tryParse(value?['coin_balance']?.toString() ?? '');
      if (balance != null) coins = balance;
      _applyDailyRewardStatus(value);
      await refreshWallet(notify: false);
      return true;
    } finally {
      dailyRewardLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshIdLevel({bool notify = true}) async {
    if (!backendConnected) return;
    final value = await backend.idLevelStatus(userId: userId);
    final level = value?['level'];
    if (level is Map) {
      idLevel = int.tryParse(level['level']?.toString() ?? '') ?? idLevel;
      idLevelExp = int.tryParse(level['exp']?.toString() ?? '') ?? idLevelExp;
      idLevelExpToNext = int.tryParse(level['exp_to_next']?.toString() ?? '') ?? idLevelExpToNext;
    }
    if (notify) notifyListeners();
  }

  bool vipPreference(String key) => vipPreferences[key] ?? false;

  Future<bool> setVipPreference(String key, bool enabled) async {
    vipError = null;
    if (!backendConnected) {
      vipPreferences[key] = enabled;
      notifyListeners();
      return true;
    }
    final result = await backend.updateVipPreference(
      userId: userId,
      key: key,
      enabled: enabled,
    );
    if (result?['ok'] != true) {
      vipError = cleanErrorMessage(
        result?['error']?.toString(),
        fallback: 'VIP setting could not be saved.',
      );
      notifyListeners();
      return false;
    }
    vipPreferences[key] = enabled;
    notifyListeners();
    return true;
  }

  Future<bool> sendVipSayHi({required String receiverUserId, required String message}) async {
    vipError = null;
    if (!backendConnected || !hasVipPrivilege('free_say_hi')) {
      vipError = 'Active VIP5 is required for Free Say Hi.';
      notifyListeners();
      return false;
    }
    final result = await backend.sendVipSayHi(
      userId: userId,
      receiverUserId: receiverUserId,
      message: message,
    );
    if (result?['ok'] != true) {
      vipError = cleanErrorMessage(
        result?['error']?.toString(),
        fallback: 'Free Say Hi could not be sent.',
      );
      notifyListeners();
      return false;
    }
    final usage = result?['usage'];
    if (usage is Map) {
      vipFreeSayHiRemaining = int.tryParse(usage['remaining']?.toString() ?? '') ?? vipFreeSayHiRemaining;
    }
    await refreshInbox(notify: false);
    notifyListeners();
    return true;
  }

  Future<bool> changeVipUniqueId(String value) async {
    vipError = null;
    final clean = value.trim();
    if (clean.isEmpty) return false;
    // Audit fix 2026-12-06 (§5.2 #7): offline the server never confirms
    // the change, so it must NOT look like a success — report the failure
    // and leave the saved ID untouched.
    if (!backendConnected) {
      vipError = 'No connection. Unique ID could not be changed.';
      notifyListeners();
      return false;
    }
    final result = await backend.changeVipUniqueId(
      userId: userId,
      customId: clean,
    );
    if (result?['ok'] != true) {
      vipError = cleanErrorMessage(
        result?['error']?.toString(),
        fallback: 'Unique ID could not be changed.',
      );
      notifyListeners();
      return false;
    }
    customVipId = result?['custom_id']?.toString() ?? clean;
    await refreshVip(notify: false);
    notifyListeners();
    return true;
  }

  /// Finish a Google sign-up that the server answered with
  /// profile_required (HTTP 428). The Google ID token was kept by
  /// [_completeGoogleSignIn]; the profile collected on the login screen
  /// is posted together with it so the server can create the account
  /// and return a session. (Permanent Google login fix, 2026-12-07.)
  Future<bool> completeGoogleSignup({
    required String name,
    required String dateOfBirthValue,
    String? countryCodeValue,
    String? countryNameValue,
    String? flagEmojiValue,
    String? genderValue,
    String? bioValue,
    String? languageValue,
    Uint8List? avatarBytes,
    String avatarExtension = 'jpg',
    String avatarContentType = 'image/jpeg',
  }) async {
    final idToken = _pendingGoogleIdToken;
    if (idToken == null || idToken.isEmpty) return false;
    if (signingIn) return false;
    signingIn = true;
    authError = null;
    notifyListeners();
    try {
      final cleanName = name.trim();
      if (cleanName.isEmpty) {
        authError = 'Enter your name.';
        return false;
      }
      final dob = DateTime.tryParse(dateOfBirthValue.trim());
      final age = dob == null ? 0 : tinniStarAgeFromDateOfBirth(dob);
      if (age < 1 || age > 120) {
        authError = 'Enter a valid date of birth.';
        return false;
      }
      final requestedLanguage =
          (languageValue ?? languagePreference.value).trim();
      final profile = <String, dynamic>{
        'display_name': cleanName,
        'age': age,
        'signature': (bioValue ?? bio).trim(),
        'country_code': (countryCodeValue ?? countryCode).trim().toUpperCase(),
        'country_name': (countryNameValue ?? countryName).trim(),
        'flag_emoji': (flagEmojiValue ?? flagEmoji).trim(),
        'gender': (genderValue ?? gender).trim().toLowerCase(),
        'language': tinniStarIsSupportedLanguage(requestedLanguage)
            ? requestedLanguage
            : 'English',
      };
      final session = await backend.startGoogleSession(
        idToken: idToken,
        profile: profile,
      );
      if (session == null) {
        authError =
            'Could not reach the login server. Check your connection and try again.';
        return false;
      }
      if (session['ok'] != true) {
        final code = session['error']?.toString() ?? '';
        authError = code.isEmpty
            ? 'Google sign-up could not be completed. Please try again.'
            : code.replaceAll('_', ' ');
        return false;
      }
      final applied = await _applySession(session, provider: 'google');
      if (!applied) return false;
      // Profile is saved; upload the avatar the same way a normal
      // profile save does (private bucket + /api/users/avatar).
      if (avatarBytes != null && avatarBytes.isNotEmpty) {
        final ext = avatarExtension.toLowerCase() == 'jpeg'
            ? 'jpg'
            : avatarExtension.toLowerCase();
        final key = await backend.uploadUserFile(
          key: 'users/$userId/dp/${DateTime.now().microsecondsSinceEpoch}.$ext',
          bytes: avatarBytes,
          contentType: avatarContentType,
        );
        if (key != null &&
            await backend.setUserAvatar(userId: userId, avatarKey: key)) {
          avatarKey = key;
        }
      }
      if (tinniStarIsSupportedLanguage(requestedLanguage)) {
        setLanguagePreference(requestedLanguage);
        await (await SharedPreferences.getInstance())
            .setString('dvx.language', requestedLanguage);
      }
      authError = null;
      needsProfileSetup = false;
      await _persistSession();
      notifyListeners();
      return true;
    } catch (_) {
      authError = 'Google sign-up could not be completed. Please try again.';
      return false;
    } finally {
      signingIn = false;
      notifyListeners();
    }
  }

  Future<bool> completeLoginProfile({
    required String name,
    required String dateOfBirthValue,
    String? countryCodeValue,
    String? countryNameValue,
    String? flagEmojiValue,
    String? genderValue,
    String? bioValue,
    String? languageValue,
    Uint8List? avatarBytes,
    String avatarExtension = 'jpg',
    String avatarContentType = 'image/jpeg',
  }) async {
    if (!isAuthenticated || !backendConnected) return false;
    final cleanName = name.trim();
    if (cleanName.isEmpty) return false;

    final nextCountryCode = (countryCodeValue ?? countryCode).trim().toUpperCase();
    final nextCountryName = (countryNameValue ?? countryName).trim();
    final nextFlagEmoji = (flagEmojiValue ?? flagEmoji).trim();
    final nextGender = (genderValue ?? gender).trim().toLowerCase();
    final nextBio = (bioValue ?? bio).trim();
    final requestedLanguage =
        (languageValue ?? languagePreference.value).trim();
    final nextLanguage = tinniStarIsSupportedLanguage(requestedLanguage)
        ? requestedLanguage
        : 'English';

    final profile = await backend.saveUserProfile(
      userId: userId,
      displayName: cleanName,
      dateOfBirth: dateOfBirthValue.trim(),
      countryCode: nextCountryCode,
      countryName: nextCountryName,
      flagEmoji: nextFlagEmoji,
      gender: nextGender,
      bio: nextBio,
      language: nextLanguage,
    );
    if (profile?['ok'] != true) {
      final code = profile?['error']?.toString() ?? '';
      authError = switch (code) {
        'age_change_limit_reached' =>
          'Age/date of birth can only be changed 3 times.',
        'country_change_limit_reached' =>
          'Country can only be changed 3 times.',
        'gender_change_limit_reached' =>
          'Gender can only be changed 3 times.',
        'profile_change_conflict_retry' =>
          'Profile changed elsewhere. Reopen profile and try again.',
        // Strong security (Vinay, 2026-11-22): the server blocks
        // gaaliyan, porn, political content and other apps' names.
        'content_blocked' =>
          'Name or bio contains a blocked word. Please change it and try again.',
        _ => code.isEmpty
            ? 'Profile details could not be saved.'
            : code.replaceAll('_', ' '),
      };
      notifyListeners();
      return false;
    }

    final returnedUser = profile?['user'];
    final previousCountry = countryCode;
    displayName = cleanName;
    dateOfBirth = dateOfBirthValue.trim();
    countryCode = nextCountryCode;
    countryName = nextCountryName;
    flagEmoji = nextFlagEmoji;
    gender = nextGender;
    bio = nextBio;
    if (returnedUser is Map) {
      dateOfBirth =
          returnedUser['date_of_birth']?.toString() ?? dateOfBirth;
      countryCode =
          returnedUser['country_code']?.toString().trim() ?? countryCode;
      countryName =
          returnedUser['country_name']?.toString().trim() ?? countryName;
      flagEmoji =
          returnedUser['flag_emoji']?.toString().trim() ?? flagEmoji;
      gender =
          returnedUser['gender']?.toString().trim().toLowerCase() ?? gender;
      bio = returnedUser['bio']?.toString().trim() ?? bio;
      ageChangeCount =
          int.tryParse(returnedUser['age_change_count']?.toString() ?? '') ??
              ageChangeCount;
      countryChangeCount =
          int.tryParse(returnedUser['country_change_count']?.toString() ?? '') ??
              countryChangeCount;
      genderChangeCount =
          int.tryParse(returnedUser['gender_change_count']?.toString() ?? '') ??
              genderChangeCount;
    }
    setLanguagePreference(nextLanguage);
    await (await SharedPreferences.getInstance())
        .setString('dvx.language', nextLanguage);

    if (avatarBytes != null && avatarBytes.isNotEmpty) {
      final ext = avatarExtension.toLowerCase() == 'jpeg'
          ? 'jpg'
          : avatarExtension.toLowerCase();
      // A DP goes to the PRIVATE bucket (users/<userId>/dp/...), not
      // the public one. When the user changes their DP, the Worker
      // deletes the old file from R2 at once (/api/users/avatar).
      final key = await backend.uploadUserFile(
        key: 'users/$userId/dp/${DateTime.now().microsecondsSinceEpoch}.$ext',
        bytes: avatarBytes,
        contentType: avatarContentType,
      );
      if (key != null &&
          await backend.setUserAvatar(userId: userId, avatarKey: key)) {
        avatarKey = key;
      }
    }

    authError = null;
    needsProfileSetup = false;
    await _persistSession();
    if (previousCountry != countryCode) {
      await refreshRooms(notify: false);
    }
    notifyListeners();
    return true;
  }

  void setLanguagePreference(String value) {
    final normalized = value.trim();
    languagePreference.value =
        tinniStarIsSupportedLanguage(normalized) ? normalized : 'English';
  }

  Future<void> saveLoginLanguagePreference(String value) async {
    final normalized = value.trim();
    if (!tinniStarIsSupportedLanguage(normalized)) return;
    _loginLanguageSelected = true;
    setLanguagePreference(normalized);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('dvx.language', normalized);
    notifyListeners();
  }

  Future<bool> saveLanguagePreference(String value) async {
    final normalized = value.trim();
    if (!tinniStarIsSupportedLanguage(normalized)) return false;
    // Apply locally first: language changes must never wait for a network round-trip.
    setLanguagePreference(normalized);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('dvx.language', normalized);
    notifyListeners();

    // The signed-in user's preference is synced independently to their account.
    // A temporary network failure must not roll back the live UI selection.
    if (!isAuthenticated || !backendConnected) return true;
    try {
      final result = await backend.setUserLanguage(
        userId: userId,
        language: normalized,
      );
      if (result?['ok'] == true) {
        authError = null;
        return true;
      }
      authError = cleanErrorMessage(
        result?['error']?.toString(),
        fallback:
            'Language is active on this device; account sync will retry later.',
      );
      notifyListeners();
      return false;
    } catch (error) {
      debugPrint('Tinni Star language preference sync failed: $error');
      authError = 'Language is active on this device; account sync is temporarily unavailable.';
      notifyListeners();
      return false;
    }
  }

  void setAvatarKey(String? key) {
    avatarKey = key;
    notifyListeners();
  }

  void setRoomAvatarKey(String roomId, String key) {
    final index = rooms.indexWhere((room) => room.id == roomId);
    if (index < 0) return;
    final room = rooms[index];
    rooms[index] = RoomSummary(
      id: room.id, displayId: room.displayId,
      name: room.name, ownerName: room.ownerName,
      ownerUserId: room.ownerUserId, online: room.online,
      seatCount: room.seatCount, avatarKey: key, partyMode: room.partyMode,
      roomMode: room.roomMode, vipOnlyLevel: room.vipOnlyLevel,
      pinPosition: room.pinPosition, giftExp: room.giftExp,
      rocketLevel: room.rocketLevel, rocketLaunchedAt: room.rocketLaunchedAt,
    );
    notifyListeners();
  }

  String get _ownedRoomCacheKey => 'tinnistar.owned_room.$userId';

  Future<RoomSummary?> _readOwnedRoomCache() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_ownedRoomCacheKey)?.trim() ?? '';
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final id = decoded['id']?.toString().trim() ?? '';
      final ownerId = decoded['ownerUserId']?.toString().trim() ?? '';
      if (id.isEmpty || ownerId != userId) return null;
      return RoomSummary(
        id: id,
        displayId: decoded['displayId']?.toString(),
        name: decoded['name']?.toString() ?? 'My Room',
        ownerName: decoded['ownerName']?.toString() ?? displayName,
        ownerUserId: ownerId,
        online: int.tryParse(decoded['online']?.toString() ?? '') ?? 0,
        seatCount: int.tryParse(decoded['seatCount']?.toString() ?? '') ?? 12,
        avatarKey: decoded['avatarKey']?.toString(),
        partyMode: decoded['partyMode']?.toString() ?? 'Friends-making Party',
        roomMode: decoded['roomMode']?.toString() ?? 'voice',
        vipOnlyLevel: int.tryParse(decoded['vipOnlyLevel']?.toString() ?? '') ?? 0,
        pinPosition: int.tryParse(decoded['pinPosition']?.toString() ?? ''),
      );
    } catch (_) {
      await preferences.remove(_ownedRoomCacheKey);
      return null;
    }
  }

  Future<void> _writeOwnedRoomCache(RoomSummary room) async {
    if (room.id.trim().isEmpty || room.ownerUserId != userId) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _ownedRoomCacheKey,
      jsonEncode(<String, Object?>{
        'id': room.id,
        'displayId': room.displayId,
        'name': room.name,
        'ownerName': room.ownerName,
        'ownerUserId': room.ownerUserId,
        'online': room.online,
        'seatCount': room.seatCount,
        'avatarKey': room.avatarKey,
        'partyMode': room.partyMode,
        'roomMode': room.roomMode,
        'vipOnlyLevel': room.vipOnlyLevel,
        'pinPosition': room.pinPosition,
      }),
    );
  }

  Future<void> _clearOwnedRoomCache() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_ownedRoomCacheKey);
  }

  /// Drops the locally cached owned room. Used when the server no longer
  /// lists that room, so a stale cache cannot resurrect a ghost room the
  /// user can enter but never use (every seat/action fails "Room not found").
  Future<void> clearOwnedRoomCache() => _clearOwnedRoomCache();

  static const String _roomsCacheKey = 'tinnistar.rooms_cache';

  /// Party list phone cache (2026-12-15): cold start par pichhli list
  /// turant dikhegi, server fresh list aakar overwrite kar degi.
  /// Sirf public room info hai -- coins/token kabhi nahi.
  Future<void> _loadCachedRooms() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_roomsCacheKey)?.trim() ?? '';
      if (raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final cached = <RoomSummary>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final id = item['id']?.toString().trim() ?? '';
        if (id.isEmpty) continue;
        cached.add(RoomSummary(
          id: id,
          displayId: item['displayId']?.toString(),
          name: item['name']?.toString() ?? 'Room',
          ownerName: item['ownerName']?.toString() ?? '',
          ownerUserId: item['ownerUserId']?.toString() ?? '',
          online: int.tryParse(item['online']?.toString() ?? '') ?? 0,
          seatCount: int.tryParse(item['seatCount']?.toString() ?? '') ?? 12,
          avatarKey: item['avatarKey']?.toString(),
          partyMode: item['partyMode']?.toString() ?? 'Friends-making Party',
          roomMode: item['roomMode']?.toString() ?? 'voice',
          vipOnlyLevel:
              int.tryParse(item['vipOnlyLevel']?.toString() ?? '') ?? 0,
          pinPosition: int.tryParse(item['pinPosition']?.toString() ?? ''),
          giftExp: int.tryParse(item['giftExp']?.toString() ?? '') ?? 0,
          rocketLevel:
              int.tryParse(item['rocketLevel']?.toString() ?? '') ?? 0,
          rocketLaunchedAt:
              int.tryParse(item['rocketLaunchedAt']?.toString() ?? '') ?? 0,
        ));
      }
      if (cached.isNotEmpty && rooms.isEmpty) {
        rooms
          ..clear()
          ..addAll(cached);
      }
    } catch (_) {
      // Cache best-effort hai; startup isse kabhi nahi rukta.
    }
  }

  Future<void> _saveCachedRooms() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _roomsCacheKey,
        jsonEncode(<Map<String, Object?>>[
          for (final room in rooms.take(60))
            <String, Object?>{
              'id': room.id,
              'displayId': room.displayId,
              'name': room.name,
              'ownerName': room.ownerName,
              'ownerUserId': room.ownerUserId,
              'online': room.online,
              'seatCount': room.seatCount,
              'avatarKey': room.avatarKey,
              'partyMode': room.partyMode,
              'roomMode': room.roomMode,
              'vipOnlyLevel': room.vipOnlyLevel,
              'pinPosition': room.pinPosition,
              'giftExp': room.giftExp,
              'rocketLevel': room.rocketLevel,
              'rocketLaunchedAt': room.rocketLaunchedAt,
            },
        ]),
      );
    } catch (_) {}
  }

  Future<void> _replaceRoomsFromRemote(List<Map<String, dynamic>> rows) async {
    final cachedOwnedRoom = await _readOwnedRoomCache();
    final byId = <String, RoomSummary>{};
    for (final row in rows) {
      final room = RoomSummary(
        id: row['id']?.toString() ?? '',
        // The server returns the room's public_id (rowToRoom), never
        // display_id. public_id follows the owner's changed ID, so the
        // room ID stays the same as the owner ID after an Owner Panel
        // ID change (Mr. Wrong, 2026-12-08).
        displayId: row['public_id']?.toString(),
        name: row['name']?.toString() ?? 'Room',
        ownerName: row['owner_name']?.toString() ?? '',
        ownerUserId: row['owner_user_id']?.toString() ?? '',
        online: int.tryParse(row['online']?.toString() ?? '') ?? 0,
        seatCount: int.tryParse(row['seat_count']?.toString() ?? '') ?? 12,
        avatarKey: row['avatar_key']?.toString(),
        partyMode: row['party_mode']?.toString() ?? 'Friends-making Party',
        roomMode: row['room_mode']?.toString() ?? 'voice',
        vipOnlyLevel: int.tryParse(row['vip_only']?.toString() ?? '') ?? 0,
        pinPosition: int.tryParse(row['pin_position']?.toString() ?? ''),
        giftExp: int.tryParse(row['sending_exp']?.toString() ?? '') ?? 0,
        rocketLevel:
            int.tryParse(row['rocket_launch_level']?.toString() ?? '') ?? 0,
        rocketLaunchedAt:
            int.tryParse(row['rocket_launched_at']?.toString() ?? '') ?? 0,
      );
      if (room.id.isEmpty ||
          (room.online <= 0 && room.ownerUserId != userId)) {
        continue;
      }
      byId[room.id] = room;
    }
    final hasOwnedRoom = byId.values.any((room) => room.ownerUserId == userId);
    if (!hasOwnedRoom && cachedOwnedRoom != null) {
      // The server list is valid and the owned room is genuinely gone,
      // so do NOT re-insert the stale cache: that created a ghost room
      // the user could enter but never use (every seat failed
      // "Room not found"). Drop the cache instead.
      await _clearOwnedRoomCache();
    }
    rooms
      ..clear()
      ..addAll(byId.values);
    unawaited(_saveCachedRooms());
    for (final room in rooms) {
      if (room.ownerUserId == userId) {
        await _writeOwnedRoomCache(room);
        break;
      }
    }
  }

  Future<RoomSummary> createRoom(
    String name, {
    int seatCount = 12,
    String partyMode = 'Friends-making Party',
    String roomMode = 'voice',
    int vipOnly = 0,
  }) async {
    final cleanName = name.trim().isEmpty ? 'New Room' : name.trim();
    final allowedSeats =
        seatCount.clamp(8, VipPolicy.maxRoomSeats(vipLevel)).toInt();
    // No backendConnected gate (2026-12-14): one slow poll flips the
    // flag false and the create POST then never reaches the server --
    // sheet closed, no room. Always try; the server answer maps below.
    final result = await backend.createRoomResult(
      ownerUserId: userId,
      ownerName: displayName,
      name: cleanName,
      seatCount: allowedSeats,
      partyMode: partyMode,
      roomMode: roomMode,
      vipOnly: vipOnly,
    );
    final roomId = result?['room_id']?.toString() ?? '';
    if (roomId.isEmpty) {
      final code = result?['error']?.toString().trim() ?? '';
      final message = switch (code) {
        'unauthorized' || 'forbidden' =>
          'Your login session expired. Sign in again and create the room.',
        'room_creation_disabled' =>
          'Room creation is disabled on the server.',
        'invalid_seat_count' =>
          'Choose a room size between 8 and 42 seats.',
        'invalid_create_room_mode' =>
          'Choose Voice Room, Game Room or Live Room.',
        'owner_and_name_required' =>
          'Room name is required.',
        'country_required_for_room' =>
          'Select your country before creating a room.',
        'room_create_storage_failed' =>
          'Room storage could not save the room. The server is being repaired.',
        'vip_only_requires_vip10' =>
          'VIP10 is required to make a VIP-only room.',
        'invalid_vip_only' =>
          'Choose Everyone, VIP 1+ or VIP 5+ for this room.',
        'room_id_taken' || 'room_id_unavailable' =>
          'A room ID could not be allocated. Please try again.',
        'user_banned' || 'user_suspended' =>
          'This account cannot create a room right now.',
        _ => code.isEmpty
            ? 'The server did not return a room ID. Please try again.'
            : 'The server could not create this room ($code).',
      };
      throw StateError(message);
    }

    final resolvedName = result?['name']?.toString().trim();
    final resolvedSeatCount =
        int.tryParse(result?['seat_count']?.toString() ?? '');
    final resolvedOnline =
        int.tryParse(result?['online']?.toString() ?? '');
    final room = RoomSummary(
      id: roomId,
      displayId: result?['public_id']?.toString() ?? publicId,
      name: resolvedName?.isNotEmpty == true ? resolvedName! : cleanName,
      ownerName: displayName,
      ownerUserId: userId,
      online: resolvedOnline ?? (result?['existing'] == true ? 0 : 1),
      seatCount: resolvedSeatCount ?? allowedSeats,
      partyMode: result?['party_mode']?.toString() ?? partyMode,
      roomMode: result?['room_mode']?.toString() ?? roomMode,
      vipOnlyLevel:
          int.tryParse(result?['vip_only']?.toString() ?? '') ?? vipOnly,
    );
    final existingIndex = rooms.indexWhere(
      (existing) => existing.id == room.id || existing.ownerUserId == userId,
    );
    if (existingIndex >= 0) {
      rooms[existingIndex] = room;
    } else {
      rooms.insert(0, room);
    }
    await _writeOwnedRoomCache(room);
    notifyListeners();
    return room;
  }

  bool spendCoins(int amount) {
    if (amount <= 0 || amount > coins) return false;
    coins -= amount;
    notifyListeners();
    return true;
  }

  void addCoins(int amount) {
    if (amount <= 0) return;
    coins += amount;
    notifyListeners();
  }

  void addDiamonds(int amount) {
    if (amount <= 0) return;
    diamonds += amount;
    notifyListeners();
  }

  void setCoinBalance(int value) {
    if (value < 0) return;
    coins = value;
    walletLoaded = true;
    notifyListeners();
  }

  void setDiamondBalance(int value) {
    if (value < 0) return;
    diamonds = value;
    walletLoaded = true;
    notifyListeners();
  }
}

/// Whole years between a date of birth and today. (Permanent Google
/// login fix, 2026-12-07: the server creates a Google account from an
/// integer `age`, while the profile form collects a date of birth.)
int tinniStarAgeFromDateOfBirth(DateTime dateOfBirth) {
  final now = DateTime.now();
  var age = now.year - dateOfBirth.year;
  if (now.month < dateOfBirth.month ||
      (now.month == dateOfBirth.month && now.day < dateOfBirth.day)) {
    age--;
  }
  return age;
}
