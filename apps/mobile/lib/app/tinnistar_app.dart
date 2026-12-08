import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../background/message_push_service.dart';
import '../core/app_identity.dart';
import '../infra/app_route_observer.dart';
import '../infra/crash_reporter.dart';
import '../infra/invite_referral_service.dart';
import '../i18n/tinnistar_localization.dart';
import '../screens/conversation_screen.dart';
import '../screens/home_shell.dart';
import '../screens/login_screen.dart';
import '../ui/tinni_style.dart';
import 'app_state.dart';

class TinniStarApp extends StatefulWidget {
  const TinniStarApp({super.key});

  @override
  State<TinniStarApp> createState() => _TinniStarAppState();
}

class _TinniStarAppState extends State<TinniStarApp> {
  final AppState state = AppState();
  final MessagePushService messagePush = MessagePushService();
  final GlobalKey<NavigatorState> _navigatorKey =
      GlobalKey<NavigatorState>();
  late final InviteReferralService inviteReferral;

  @override
  void initState() {
    super.initState();
    CrashReporter.configure(
      backend: state.backend,
      userId: () => state.userId,
    );
    state.addListener(_syncMessagePush);
    inviteReferral = InviteReferralService(state);
    unawaited(inviteReferral.initialize());
    // FCM 2026-12-07: wire the push channel so a notification tap can
    // open the right screen once the user is signed in.
    unawaited(messagePush.initialize());
    unawaited(state.initialize().whenComplete(_syncMessagePush));
  }

  void _syncMessagePush() {
    unawaited(messagePush.sync(state));
    _maybeOpenNotification();
  }

  /// Opens the screen for a notification tap, once. Only direct-message
  /// notifications open a screen here: the sender is resolved from the
  /// inbox (DirectMessage.id = peer user id) with the raw sender id as
  /// the fallback name. Calls are handled by MessagesScreen's incoming
  /// call poller instead, so incoming_call / missed_call do nothing.
  /// Treasury pushes (Owner Panel send/withdraw) open no screen: the
  /// coins already landed, so the wallet is refreshed at once and the
  /// Normal wallet shows the new balance immediately.
  void _maybeOpenNotification() {
    if (!state.isAuthenticated) return;
    final open = messagePush.takePendingNotificationOpen();
    if (open == null) return;
    if (open['type'] == 'treasury_coins_received' ||
        open['type'] == 'treasury_coins_withdrawn') {
      unawaited(state.refreshWallet());
      return;
    }
    if (open['type'] != 'direct_message') return;
    final senderId = open['tinnistar_sender_user_id']?.trim() ?? '';
    if (senderId.isEmpty) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    var senderName = senderId;
    for (final item in state.messages) {
      if (item.id == senderId) {
        senderName = item.name;
        break;
      }
    }
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(
          state: state,
          otherUserId: senderId,
          otherName: senderName,
        ),
      ),
    );
  }

  @override
  void dispose() {
    state.removeListener(_syncMessagePush);
    inviteReferral.dispose();
    state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppIdentity.appName,
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: buildTinniStyleTheme(),
      navigatorObservers: <NavigatorObserver>[AppRouteObserver()],
      builder: (context, child) => Directionality(
        textDirection: tinniStarIsRtlLanguage(state.languagePreference.value)
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: AnimatedBuilder(
          animation: state,
          builder: (context, _) {
            final room = state.minimizedRoom;
            return TinniStarGlobalBackground(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: child ?? const SizedBox.shrink(),
                  ),
                  if (room != null)
                    Positioned.fill(
                      child: SafeArea(
                        child: MinimizedRoomBubble(
                          state: state,
                          room: room,
                          onResume: state.minimizedRoomResume,
                          onClose: state.minimizedRoomClose,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
      home: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          if (state.isInitializing) {
            return const Scaffold(
              body: TinniBackground(
                child: Center(child: CircularProgressIndicator()),
              ),
            );
          }
          if (!state.isAuthenticated || state.needsProfileSetup) {
            return LoginScreen(state: state);
          }
          return HomeShell(state: state);
        },
      ),
    );
  }}
