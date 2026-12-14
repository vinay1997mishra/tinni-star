// H5 pages (VIP, Store, games) load from the backend in a WebView,
// so the app stays small and content updates without a new APK.
//
// The content base is stored in fragments (see hidden_url.dart), hidden-
// style, so the backend address never shows in the app code.
import 'dart:async';
import '../core/nav_guard.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../app/app_state.dart';
import '../core/hidden_url.dart';
import '../infra/backend_api.dart';
import '../infra/play_billing.dart';
import '../screens/recharge_screen.dart';

/// H5 pages the app can open.
enum H5Page {
  vip,
  store,
  ludo,
  girlsParty,
  greedyGirl,
  aviator,
  lucky777,
  megaWheel,
  dragonTiger,
  rocketFly,
  partyBanners,
  roomEventsBanners,
  roomEvents,
  // GCloud game pages (2026-12-11, shared H5 + live GCloud API):
  // Chess lobby + board, Ludo lobby, Uno lobby + board. These live
  // ONLY in the shared public GCS bucket — the Worker cannot sign
  // them (not in H5_PAGE_KEYS), so they load direct from GCS with
  // ?api=<GCloud API base> (see _loadPage).
  chessLobby,
  chess,
  ludoLobby,
  unoLobby,
  uno,
  // Worker-backed H5 pages: live in this app's R2 + H5_PAGE_KEYS, so
  // they load through the signed-R2 flow below (same-origin Worker
  // API, ?userId=&token=). The app's native screens stay as fallback.
  cp,
  familyDetail,
  familyMembers,
  familyMonthlyRanking,
  familyRooms,
  topFamilies,
  weeklySignin,
  ranking,
  roomGiftRanking,
  wishingWell,
  giftUpload,
}

/// Resolves an [H5Page] to its backend URL.
///
/// The base address is kept encoded so it never appears as readable text
/// in the app. It decodes to the public content base at runtime.
class H5Urls {
  const H5Urls._();

  static String get base => decodeHidden(kHiddenAssetBaseFragments);

  /// Live GCloud game API (2026-12-11): the shared H5 game pages
  /// (Chess / Ludo / Uno) fetch this base from their `?api=` param.
  /// Public, unauthenticated Cloud Run URL — same class as the public
  /// GCS bucket URL hardcoded below, not the hidden Worker address.
  static const String gcloudApiBase =
      'https://h5-games-api-707253591834.us-central1.run.app';

  /// Pages that load direct from the shared public GCS bucket (never
  /// through a signed R2 URL): the room-events pages (2026-12-10) and
  /// the GCloud game pages (2026-12-11). The files live only in the
  /// shared bucket, not in this app's private R2.
  static bool isDirectGcs(H5Page page) {
    return switch (page) {
      H5Page.roomEventsBanners ||
      H5Page.roomEvents ||
      H5Page.chessLobby ||
      H5Page.chess ||
      H5Page.ludo ||
      H5Page.ludoLobby ||
      H5Page.unoLobby ||
      H5Page.uno ||
      H5Page.aviator ||
      H5Page.greedyGirl ||
      H5Page.girlsParty ||
      H5Page.lucky777 ||
      H5Page.megaWheel ||
      H5Page.dragonTiger => true,
      _ => false,
    };
  }

  /// GCloud game pages: load direct from GCS with ?api=<GCloud base>
  /// (Chess / Ludo / Uno — lobby + board). The Ludo board moved here
  /// from the signed-R2 flow: the R2 copy is the old Worker version,
  /// the GCS copy is the new GCloud board.
  static bool isGcloudGame(H5Page page) {
    return switch (page) {
      H5Page.chessLobby ||
      H5Page.chess ||
      H5Page.ludo ||
      H5Page.ludoLobby ||
      H5Page.unoLobby ||
      H5Page.uno => true,
      _ => false,
    };
  }

  /// Worker-backed H5 pages that read `userId` + `token` from the URL
  /// query (their own contract — same as the room-events pages):
  /// CP / Family / Weekly / Ranking / Wishing Well / Room gift
  /// ranking. _loadPage appends both for these pages only; the
  /// bridge-driven pages (VIP / Store / Girls Party / Greedy Girl)
  /// never get them.
  static bool needsWorkerAuth(H5Page page) {
    return switch (page) {
      H5Page.cp ||
      H5Page.familyDetail ||
      H5Page.familyMembers ||
      H5Page.familyMonthlyRanking ||
      H5Page.familyRooms ||
      H5Page.topFamilies ||
      H5Page.weeklySignin ||
      H5Page.ranking ||
      H5Page.roomGiftRanking ||
      H5Page.wishingWell => true,
      _ => false,
    };
  }

  /// R2 key of the page (no leading slash). The app mints a signed URL
  /// for this key before loading the page — the link is never hardcoded.
  static String keyFor(H5Page page) {
    return switch (page) {
      H5Page.vip => 'vip/vip.html',
      H5Page.store => 'store/store.html',
      H5Page.ludo => 'ludo.html',
      H5Page.girlsParty => 'tinni/girls-party.html',
      // Greedy Girl (2026-12-14): Tinni ki apni copy tinni/ prefix
      // par, direct-GCS — signed-R2/Worker purani green food wali
      // file serve kar raha tha, isliye naya red design dikha nahi.
      H5Page.greedyGirl => 'tinni/greedy-girl.html',
      H5Page.aviator => 'aviator.html',
      // Lucky 777 (2026-12-14): Tinni ki apni copy bucket ke
      // tinni/ prefix par hai (app separation), Aviator jaisi
      // direct-GCS load + ?app=tinni forced.
      H5Page.lucky777 => 'tinni/lucky777.html',
      // Mega Wheel (2026-12-14): Lucky 777 jaisi Tinni ki apni
      // copy tinni/ prefix par, direct-GCS + ?app=tinni forced.
      // Tinni bet 200 se start (amounts H5/backend config se).
      H5Page.megaWheel => 'tinni/megawheel.html',
      // Dragon Tiger (2026-12-14): Mega Wheel jaisi Tinni ki apni
      // copy tinni/ prefix par, direct-GCS + ?app=tinni forced.
      // Tinni bet 200 se start (amounts H5/backend config se).
      H5Page.dragonTiger => 'tinni/dragontiger.html',
      H5Page.rocketFly => 'rocket-fly.html',
      H5Page.partyBanners => 'party-banners.html',
      H5Page.roomEventsBanners => 'room-events-banners.html',
      H5Page.roomEvents => 'room-events.html',
      H5Page.chessLobby => 'chess-lobby.html',
      H5Page.chess => 'chess.html',
      H5Page.ludoLobby => 'ludo-lobby.html',
      H5Page.unoLobby => 'uno-lobby.html',
      H5Page.uno => 'uno.html',
      H5Page.cp => 'cp.html',
      H5Page.familyDetail => 'family-detail.html',
      H5Page.familyMembers => 'family-members.html',
      H5Page.familyMonthlyRanking => 'family-monthly-ranking.html',
      H5Page.familyRooms => 'family-rooms.html',
      H5Page.topFamilies => 'top-families.html',
      H5Page.weeklySignin => 'weekly-signin.html',
      H5Page.ranking => 'ranking.html',
      H5Page.roomGiftRanking => 'room-gift-ranking.html',
      H5Page.wishingWell => 'wishing-well.html',
      H5Page.giftUpload => 'gift-upload.html',
    };
  }

  static String urlFor(H5Page page) {
    final DateTime _now = DateTime.now();
    final String t = '${_now.year}${_now.month}${_now.day}${_now.hour}';
    // Direct-GCS pages (2026-12-10 room events, 2026-12-11 GCloud
    // games): the files live only in the shared public bucket, NOT
    // in this app's private R2 — load them direct from GCS, never
    // through a signed R2 URL (the keys do not exist in this app's
    // bucket, so signing would fail and the page would never load).
    if (isDirectGcs(page)) {
      return 'https://storage.googleapis.com/darkvibex-h5/${keyFor(page)}?t=$t';
    }
    final String b = base;
    final String path = switch (page) {
      H5Page.vip => '/vip/vip.html',
      H5Page.store => '/store/store.html',
      H5Page.ludo => '/ludo.html',
      H5Page.girlsParty => '/tinni/girls-party.html',
      H5Page.greedyGirl => '/tinni/greedy-girl.html',
      H5Page.aviator => '/aviator.html',
      H5Page.lucky777 => '/tinni/lucky777.html',
      H5Page.megaWheel => '/tinni/megawheel.html',
      H5Page.dragonTiger => '/tinni/dragontiger.html',
      H5Page.rocketFly => '/rocket-fly.html',
      H5Page.partyBanners => '/party-banners.html',
      H5Page.cp => '/cp.html',
      H5Page.familyDetail => '/family-detail.html',
      H5Page.familyMembers => '/family-members.html',
      H5Page.familyMonthlyRanking => '/family-monthly-ranking.html',
      H5Page.familyRooms => '/family-rooms.html',
      H5Page.topFamilies => '/top-families.html',
      H5Page.weeklySignin => '/weekly-signin.html',
      H5Page.ranking => '/ranking.html',
      H5Page.roomGiftRanking => '/room-gift-ranking.html',
      H5Page.wishingWell => '/wishing-well.html',
      H5Page.giftUpload => '/gift-upload.html',
      // Unreachable: the direct-GCS branch above returns first.
      H5Page.roomEventsBanners => '/room-events-banners.html',
      H5Page.roomEvents => '/room-events.html',
      H5Page.chessLobby => '/chess-lobby.html',
      H5Page.chess => '/chess.html',
      H5Page.ludoLobby => '/ludo-lobby.html',
      H5Page.unoLobby => '/uno-lobby.html',
      H5Page.uno => '/uno.html',
    };
    // Fresh load every time: H5 lives on the backend (R2) and must update
    // without a new APK. A timestamp makes each load a unique URL, so the
    // WebView never serves a stale cached page (Vinay, 2026-12-03).
    return '$b$path?t=$t';
  }

  /// Caller query params pehle, forced app/api/auth baad me — koi
  /// caller `app=` ko dusri app par override nahi kar sakta. Har H5
  /// load isi app ke naam ke saath jaata hai; page ke andar missing/
  /// invalid app par koi request nahi jaati (fail-closed wiring).
  static Map<String, String> forcedQuery({
    Map<String, String>? extra,
    required Map<String, String> forced,
  }) => <String, String>{...?extra, ...forced};

  static String titleFor(H5Page page) {
    return switch (page) {
      H5Page.vip => 'VIP',
      H5Page.store => 'Store',
      H5Page.ludo => 'Ludo',
      H5Page.girlsParty => 'Girls Party',
      H5Page.greedyGirl => 'Greedy Girl',
      H5Page.aviator => 'Aviator',
      H5Page.lucky777 => 'Lucky 777',
      H5Page.megaWheel => 'Mega Wheel',
      H5Page.dragonTiger => 'Dragon Tiger',
      H5Page.rocketFly => 'Rocket',
      H5Page.partyBanners => 'Party',
      H5Page.roomEventsBanners => 'Events',
      H5Page.roomEvents => 'Events',
      H5Page.chessLobby => 'Chess',
      H5Page.chess => 'Chess',
      H5Page.ludoLobby => 'Ludo',
      H5Page.unoLobby => 'Uno',
      H5Page.uno => 'Uno',
      H5Page.cp => 'CP',
      H5Page.familyDetail => 'Family',
      H5Page.familyMembers => 'Family',
      H5Page.familyMonthlyRanking => 'Family',
      H5Page.familyRooms => 'Family',
      H5Page.topFamilies => 'Top Families',
      H5Page.weeklySignin => 'Weekly Sign-in',
      H5Page.ranking => 'Rankings',
      H5Page.roomGiftRanking => 'Room Gift Ranking',
      H5Page.wishingWell => 'Wishing Well',
      H5Page.giftUpload => 'Gift Upload',
    };
  }
}

/// A bare H5 WebView (no Scaffold/AppBar) for embedding in an overlay,
/// e.g. a game panel over the live room. The full-screen route below
/// reuses the same widget.
///
/// When [state] is given and the page is the Store, the page gets a
/// `DvxStore` JS bridge so its buttons really buy / equip / send / show
/// the bag through the app's backend (the H5 page never sees the backend
/// address or the session itself). The bridge answers through
/// `window.__dvxStoreResult({...})` in the page.
class H5WebView extends StatefulWidget {
  const H5WebView({
    super.key,
    required this.page,
    this.onLoadError,
    this.state,
    this.onContentTop,
    this.queryParams,
    this.onBannersMessage,
    this.onEventBannersMessage,
    this.onRankingMessage,
    this.horizontalGestures = false,
  });

  final H5Page page;
  final VoidCallback? onLoadError;
  final AppState? state;

  /// Extra query params for the page (e.g. rocket level for rocket-fly).
  final Map<String, String>? queryParams;

  /// Banner taps from the Party banners page (party-banners.html):
  /// the page posts `{action, target, ...}` on the `DvxBanners` JS
  /// channel and the caller routes it to the native pages (same
  /// targets as the native carousel it replaces).
  final ValueChanged<Map<String, dynamic>>? onBannersMessage;

  /// Room events banner taps (room-events-banners.html and the
  /// events page room-events.html): the pages post
  /// `{action, target, ...}` on the `DvxEventBanners` JS channel and
  /// the caller routes them (event page full screen / room / external
  /// URL) and closes the events page on `{action:'close'}`.
  final ValueChanged<Map<String, dynamic>>? onEventBannersMessage;

  /// Ranking row taps (ranking.html, 2026-12-11): the page posts
  /// `{action:'openRoom', room_id, ...}` / `{action:'openProfile',
  /// user_id, ...}` on the `DvxRanking` JS channel and the caller
  /// routes them (open the room / the user profile). Anonymous rows
  /// are never tappable in the page, same as the native screen.
  final ValueChanged<Map<String, dynamic>>? onRankingMessage;

  /// Let horizontal drags reach the WebView (Tinni T5, 2026-12-11):
  /// the banner carousels sit inside a PageView (Party = page 0) and
  /// webview_flutter's default recognizers are vertical-only, so a
  /// rightward drag on page 0 is held by the PageView and never reaches
  /// the H5 swipe handler — swipe LEFT works, swipe RIGHT does not.
  /// Default false: every other H5 page is unchanged.
  /// (v2, 2026-12-11: `EagerGestureRecognizer` — a plain
  /// `HorizontalDragGestureRecognizer` still races the PageView's own
  /// horizontal recognizer in the gesture arena and loses ~half the
  /// time (emulator verify: 3/7). Eager claims the gesture on pointer
  /// down, so every touch on the banner reaches the WebView. Taps still
  /// work — the WebView handles them internally once it gets the events.)
  final bool horizontalGestures;

  /// Reports the top edge (px from the WebView top) of the page's
  /// `.topbar` once the page lays out. The game overlay uses it to park
  /// its close (X) button just above the game content — the game is
  /// bottom-anchored inside the WebView, so the overlay top is far above
  /// the game on tall phones. Null = caller does not need it.
  final ValueChanged<double>? onContentTop;

  @override
  State<H5WebView> createState() => H5WebViewState();
}

class H5WebViewState extends State<H5WebView> {
  // Nullable: creating a WebViewController throws when no WebView platform
  // is registered (flutter test on the VM has none). Null = unavailable;
  // the widget then reports a load error so the caller falls back.
  WebViewController? _controller;
  bool _failed = false;
  int _loadAttempts = 0;

  // Ludo One Time Offer bridge (2026-12-12): sirf lobby page par.
  PlayBillingService? _offerBilling;
  StreamSubscription<dynamic>? _offerSub;
  final Map<String, dynamic> _offerPurchases = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    final WebViewController controller;
    try {
      controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.transparent)
        ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (widget.page == H5Page.ludoLobby) {
              unawaited(_injectOfferBridge());
            }
            unawaited(_reportContentTop());
            // VIP page (F9, 2026-12-10): push the user's LIVE VIP
            // level/EXP into the page. The page's own fetch needs a
            // token in the URL, which the app never puts there, so
            // without this it showed its hardcoded demo VIP 8.
            if (widget.page == H5Page.vip && widget.state != null) {
              final state = widget.state!;
              unawaited(
                _controller?.runJavaScript(
                  'window.__dvxVipData && window.__dvxVipData({level: ${state.vipLevel}, expBalance: ${state.vipExpBalance}})',
                ),
              );
            }
            // Layout settles once images/fonts arrive — measure again
            // so the reported top is the final one.
            Future<void>.delayed(const Duration(milliseconds: 800), () {
              if (mounted) unawaited(_reportContentTop());
            });
          },
          onWebResourceError: (WebResourceError error) {
            if (error.isForMainFrame != true || _failed) return;
            // The signed URL may have expired (120s window on a slow
            // network) — mint a fresh one and retry before failing.
            if (_loadAttempts < 3) {
              unawaited(_loadPage());
            } else {
              _failed = true;
              widget.onLoadError?.call();
            }
          },
        ),
      );
    } catch (_) {
      // No WebView platform registered (flutter test on the VM has none)
      // — WebViewController() throws an assertion there. Report a load
      // error after this frame (calling it now would setState during
      // build) so the caller falls back (Party page -> native carousel)
      // instead of crashing the whole widget tree.
      _failed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onLoadError?.call();
      });
      return;
    }
    _controller = controller;
    if (widget.page == H5Page.store && widget.state != null) {
      controller.addJavaScriptChannel(
        'DvxStore',
        onMessageReceived: (JavaScriptMessage message) {
          _handleStoreMessage(message.message);
        },
      );
    }
    if (widget.page == H5Page.partyBanners ||
        widget.page == H5Page.ludo) {
      // Party banners page (2026-12-10): taps come back on the
      // DvxBanners channel as JSON; the caller routes them to the
      // native pages. No state needed here — routing lives in the
      // caller, same as the native carousel's onTap handlers.
      controller.addJavaScriptChannel(
        'DvxBanners',
        onMessageReceived: (JavaScriptMessage message) {
          try {
            final decoded = jsonDecode(message.message);
            if (decoded is Map<String, dynamic>) {
              widget.onBannersMessage?.call(decoded);
            }
          } catch (_) {
            // Ignore malformed banner messages.
          }
        },
      );
    }
    if (widget.page == H5Page.roomEventsBanners ||
        widget.page == H5Page.roomEvents) {
      // Room events pages (2026-12-10): taps and the events page
      // close button come back on the DvxEventBanners channel as
      // JSON; the caller routes them. No state needed here —
      // routing lives in the caller, same as DvxBanners above.
      controller.addJavaScriptChannel(
        'DvxEventBanners',
        onMessageReceived: (JavaScriptMessage message) {
          try {
            final decoded = jsonDecode(message.message);
            if (decoded is Map<String, dynamic>) {
              widget.onEventBannersMessage?.call(decoded);
            }
          } catch (_) {
            // Ignore malformed banner messages.
          }
        },
      );
    }
    if (widget.page == H5Page.ranking) {
      // Ranking page (2026-12-11): row taps come back on the
      // DvxRanking channel as JSON; the caller routes them to the
      // room / profile, same as the native RankingScreen's row taps.
      controller.addJavaScriptChannel(
        'DvxRanking',
        onMessageReceived: (JavaScriptMessage message) {
          try {
            final decoded = jsonDecode(message.message);
            if (decoded is Map<String, dynamic>) {
              widget.onRankingMessage?.call(decoded);
            }
          } catch (_) {
            // Ignore malformed ranking messages.
          }
        },
      );
    }
    if ((widget.page == H5Page.girlsParty ||
            widget.page == H5Page.greedyGirl ||
            widget.page == H5Page.aviator ||
            widget.page == H5Page.lucky777 ||
            widget.page == H5Page.megaWheel ||
            widget.page == H5Page.dragonTiger) &&
        widget.state != null) {
      final platformController = controller.platform;
      if (platformController is AndroidWebViewController) {
        unawaited(
          platformController.setMediaPlaybackRequiresUserGesture(false),
        );
      }
      controller.addJavaScriptChannel(
        'a',
        onMessageReceived: (JavaScriptMessage message) {
          _handleGameMessage(message.message);
        },
      );
    }
    if (widget.page == H5Page.ludoLobby) {
      controller.addJavaScriptChannel(
        'DvxOffer',
        onMessageReceived: (JavaScriptMessage message) {
          unawaited(_handleOfferMessage(message.message));
        },
      );
      final billing = PlayBillingService();
      _offerBilling = billing;
      _offerSub = billing.purchaseStream.listen(_onOfferPurchases);
      // Adhoori purchase (verify se pehle app band) dobara page tak
      // pahunche — server order id se dedupe karta hai.
      unawaited(billing.restore());
    }
    unawaited(_loadPage());
  }

  Future<void> _injectOfferBridge() async {
    try {
      await _controller?.runJavaScript(
        "window.VybeD = window.VybeD || {};"
        "window.VybeD.buyOffer = function(productId) {"
        "  DvxOffer.postMessage(JSON.stringify({action:'buyOffer',"
        "    productId: productId || ''}));"
        "};"
        "window.VybeD.offerComplete = function(orderId) {"
        "  DvxOffer.postMessage(JSON.stringify({action:'offerComplete',"
        "    orderId: orderId || ''}));"
        "};",
      );
    } catch (_) {}
  }

  void _offerResult(Map<String, dynamic> result) {
    if (!mounted) return;
    unawaited(
      _controller?.runJavaScript(
        'window.__vybeDOfferResult && '
        'window.__vybeDOfferResult(${jsonEncode(result)});',
      ),
    );
  }

  Future<void> _handleOfferMessage(String raw) async {
    final billing = _offerBilling;
    if (billing == null) return;
    Map<String, dynamic> msg;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      msg = decoded;
    } catch (_) {
      return;
    }
    switch ((msg['action'] ?? '').toString()) {
      case 'buyOffer':
        final productId = (msg['productId'] ?? '').toString().trim();
        final started = await billing.buyOffer(
          productId.isEmpty ? PlayBillingService.offerProductId : productId,
        );
        if (!started) {
          // Play product abhi nahi hai / billing band hai: page
          // honestly "Payments are not available yet" dikhata hai.
          _offerResult(<String, dynamic>{
            'type': 'offer_error',
            'code': 'unavailable',
          });
        }
      case 'offerComplete':
        // Server credit kar chuka hai; ab acknowledge karo (consume
        // kabhi nahi — offer non-consumable hai).
        final orderId = (msg['orderId'] ?? '').toString();
        final purchase = _offerPurchases[orderId];
        if (purchase != null) {
          await billing.complete(purchase);
          _offerPurchases.remove(orderId);
        }
    }
  }

  void _onOfferPurchases(List<dynamic> purchases) {
    for (final purchase in purchases) {
      if (purchase.productID != PlayBillingService.offerProductId) continue;
      switch (purchase.status.toString()) {
        case 'PurchaseStatus.purchased':
        case 'PurchaseStatus.restored':
          final orderId = (purchase.purchaseID ?? '').toString();
          _offerPurchases[orderId] = purchase;
          _offerResult(<String, dynamic>{
            'type': 'offer_purchase',
            'purchase_token':
                purchase.verificationData.serverVerificationData,
            'product_id': purchase.productID,
            'order_id': orderId,
          });
        case 'PurchaseStatus.pending':
          _offerResult(<String, dynamic>{
            'type': 'offer_error',
            'code': 'pending',
          });
        case 'PurchaseStatus.canceled':
          _offerResult(<String, dynamic>{
            'type': 'offer_error',
            'code': 'cancelled',
          });
        default:
          _offerResult(<String, dynamic>{
            'type': 'offer_error',
            'code': 'unavailable',
          });
      }
    }
  }

  @override
  void dispose() {
    unawaited(_offerSub?.cancel());
    _offerBilling?.dispose();
    super.dispose();
  }

  /// Loads the page through a freshly minted signed URL (random one-time
  /// path, 120s expiry, tied to the logged-in user). If minting fails or
  /// the load fails, mints a fresh URL and retries — up to 3 attempts —
  /// before reporting the error.
  Future<void> _loadPage() async {
    _loadAttempts++;
    // GCloud game pages (2026-12-11): direct GCS load with the live
    // GCloud API base. The pages read `?api=&room=&user=&name=&token=`
    // themselves (Chess/Ludo/Uno lobby + board contract) and call the
    // GCloud API with the token as Bearer. `app=tinni` tells the
    // shared page which app opened it (coin amounts differ per app).
    // The token rides in the query here because the pages need it to
    // build their own Authorization header — same as the room-events
    // branch below, which the Worker itself also accepts (?token=).
    if (H5Urls.isGcloudGame(widget.page)) {
      final String? token = BackendApi.sessionToken;
      final AppState? state = widget.state;
      final Uri url = Uri.parse(H5Urls.urlFor(widget.page)).replace(
        queryParameters: H5Urls.forcedQuery(
          extra: widget.queryParams,
          forced: <String, String>{
            'api': H5Urls.gcloudApiBase,
            'app': BackendApi.appId,
            if (state != null && state.userId.trim().isNotEmpty)
              'user': state.userId.trim(),
            if (state != null && state.displayName.trim().isNotEmpty)
              'name': state.displayName.trim(),
            if (token != null && token.trim().isNotEmpty)
              'token': token.trim(),
          },
        ),
      );
      final controller = _controller;
      if (controller == null || !mounted) return;
      controller.loadRequest(url);
      return;
    }
    // Room events pages (2026-12-10): direct GCS load, no signed R2
    // URL — the files live only in the shared public bucket. The page
    // fetches owner banners from `?api=` (this app's Worker origin)
    // with the session `?token=`; without them it shows its built-ins.
    if (widget.page == H5Page.roomEventsBanners ||
        widget.page == H5Page.roomEvents) {
      final String? token = BackendApi.sessionToken;
      final Uri url = Uri.parse(H5Urls.urlFor(widget.page)).replace(
        queryParameters: H5Urls.forcedQuery(
          extra: widget.queryParams,
          forced: <String, String>{
            'app': BackendApi.appId,
            if (token != null && token.trim().isNotEmpty)
              'token': token.trim(),
            'api': BackendApi.origin,
          },
        ),
      );
      final controller = _controller;
      if (controller == null || !mounted) return;
      controller.loadRequest(url);
      return;
    }
    // Aviator (2026-12-13) + Lucky 777 / Mega Wheel / Dragon
    // Tiger (2026-12-14,
    // tinni/ prefix wali copy): direct GCS load, bridge driven
    // like Greedy Girl — ?app= forced, token URL me nahi, saara
    // data window.a bridge se aata hai.
    if (widget.page == H5Page.aviator ||
        widget.page == H5Page.greedyGirl ||
        widget.page == H5Page.girlsParty ||
        widget.page == H5Page.lucky777 ||
        widget.page == H5Page.megaWheel ||
        widget.page == H5Page.dragonTiger) {
      final Uri baseUri = Uri.parse(H5Urls.urlFor(widget.page));
      final Uri url = baseUri.replace(
        queryParameters: H5Urls.forcedQuery(
          extra: <String, String>{
            ...baseUri.queryParameters,
            ...?widget.queryParams,
          },
          forced: <String, String>{'app': BackendApi.appId},
        ),
      );
      final controller = _controller;
      if (controller == null || !mounted) return;
      controller.loadRequest(url);
      return;
    }
    final String? signed = await const BackendApi().signH5Page(
      key: H5Urls.keyFor(widget.page),
    );
    if (!mounted) return;
    if (signed == null || signed.isEmpty) {
      if (_loadAttempts < 3) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (mounted) unawaited(_loadPage());
      } else if (!_failed) {
        _failed = true;
        widget.onLoadError?.call();
      }
      return;
    }
    final String? token = BackendApi.sessionToken;
    final Uri signedUri = Uri.parse(signed);
    // Audit fix 2026-12-06 (§5.2 #15): the session JWT rides in the
    // Authorization header, never in the URL query (?token=…) where
    // WebView history/logs can leak it. The signed URL itself already
    // ties the page load to the logged-in user.
    final Uri url = signedUri.replace(
      queryParameters: H5Urls.forcedQuery(
        extra: <String, String>{
          ...signedUri.queryParameters,
          ...?widget.queryParams,
        },
        forced: <String, String>{
          'app': BackendApi.appId,
        // Worker-backed H5 pages (CP / Family / Ranking / Weekly /
        // Wishing Well / Room gift ranking) read `userId` + `token`
        // from the query — their own contract; the pages fetch the
        // Worker API same-origin with that token. Bridge-driven
        // pages (VIP / Store / Girls Party / Greedy Girl) never get
        // them — their data comes through the app bridges instead.
          if (H5Urls.needsWorkerAuth(widget.page)) ...{
            if (widget.state != null &&
                widget.state!.userId.trim().isNotEmpty)
              'userId': widget.state!.userId.trim(),
            if (token != null && token.trim().isNotEmpty)
              'token': token.trim(),
          },
        },
      ),
    );
    final headers = <String, String>{
      'x-app-id': BackendApi.appId,
      if (token != null && token.trim().isNotEmpty)
        'Authorization': 'Bearer ${token.trim()}',
    };
    final controller = _controller;
    if (controller == null) return;
    controller.loadRequest(url, headers: headers);
  }

  /// Measures the page's `.topbar` top edge and reports it to
  /// [H5WebView.onContentTop] (game overlay X placement). -1 = no topbar.
  Future<void> _reportContentTop() async {
    final callback = widget.onContentTop;
    if (callback == null) return;
    try {
      final result = await _controller?.runJavaScriptReturningResult(
        "(function(){var el=document.querySelector('.topbar');"
        "return el?el.getBoundingClientRect().top:-1;})()",
      );
      final top = (result as num?)?.toDouble();
      if (mounted && top != null) callback(top);
    } catch (_) {
      // Measurement is best-effort; the caller falls back to the top.
    }
  }

  @override
  void didUpdateWidget(H5WebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The controller is created once in initState, so when the overlay
    // switches games (e.g. Greedy Girl -> Girls Party) the WebView must
    // reload — otherwise the old page (and its video) stays on screen
    // under the new title (Vinay, 2026-12-03: Girls Party showed a
    // black broken video player instead of the game).
    if (oldWidget.page != widget.page) {
      _failed = false;
      _loadAttempts = 0;
      widget.onContentTop?.call(-1);
      unawaited(_loadPage());
    }
  }

  void _storeResult(Map<String, dynamic> result) {
    if (!mounted) return;
    final String payload = jsonEncode(result);
    _controller?.runJavaScript(
      'window.__dvxStoreResult && window.__dvxStoreResult($payload);',
    );
  }

  /// Push a live event into the page (Mr. Wrong, 2026-12-05). The page
  /// defines window.__dvxLiveEvent to handle it; if it does not, the
  /// call is a no-op. Used for game results on the game channel.
  void pushLiveEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final String payload = jsonEncode(event);
    unawaited(
      _controller?.runJavaScript(
        'window.__dvxLiveEvent && window.__dvxLiveEvent($payload);',
      ),
    );
  }

  Future<void> _handleStoreMessage(String raw) async {
    final AppState? state = widget.state;
    if (state == null) return;
    late final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final String req = (msg['req'] ?? '').toString();
    final String action = (msg['action'] ?? '').toString();
    final String itemId = (msg['item_id'] ?? '').toString();
    final String itemName = (msg['item_name'] ?? '').toString();
    try {
      switch (action) {
        case 'balance':
          await state.refreshWallet(notify: false);
          _storeResult(<String, dynamic>{
            'req': req,
            'ok': true,
            'coins': state.coins,
          });
        case 'bag':
          final Map<String, dynamic>? res = await state.backend.cosmetics(
            userId: state.userId,
          );
          final List<dynamic> owned =
              (res?['owned'] as List<dynamic>?) ?? <dynamic>[];
          _storeResult(<String, dynamic>{
            'req': req,
            'ok': true,
            'owned': owned,
          });
        case 'unequip':
          if (itemId.isEmpty) {
            _storeResult(<String, dynamic>{
              'req': req,
              'ok': false,
              'error': 'no_item',
            });
            return;
          }
          final Map<String, dynamic>? removed = await state.backend
              .unequipCosmetic(userId: state.userId, itemId: itemId);
          await state.refreshCosmetics(notify: false);
          _storeResult(<String, dynamic>{
            'req': req,
            'ok': removed?['ok'] == true,
            'error': removed?['ok'] == true
                ? null
                : (removed?['error'] ?? 'failed').toString(),
            'coins': state.coins,
            'name': itemName,
          });
        case 'purchase':
          if (itemId.isEmpty) {
            _storeResult(<String, dynamic>{
              'req': req,
              'ok': false,
              'error': 'no_item',
            });
            return;
          }
          final Map<String, dynamic>? bought = await state.backend
              .purchaseCosmetic(userId: state.userId, itemId: itemId);
          if (bought?['ok'] == true) {
            await state.backend.equipCosmetic(
              userId: state.userId,
              itemId: itemId,
            );
            await state.refreshWallet(notify: false);
            await state.refreshCosmetics(notify: false);
            _storeResult(<String, dynamic>{
              'req': req,
              'ok': true,
              'coins': state.coins,
              'name': itemName,
            });
          } else {
            final String error = (bought?['error'] ?? 'failed').toString();
            if (error == 'already_owned') {
              final Map<String, dynamic>? equipped = await state.backend
                  .equipCosmetic(userId: state.userId, itemId: itemId);
              await state.refreshCosmetics(notify: false);
              _storeResult(<String, dynamic>{
                'req': req,
                'ok': equipped?['ok'] == true,
                'error': equipped?['ok'] == true ? null : 'equip_failed',
                'already_owned': true,
                'coins': state.coins,
                'name': itemName,
              });
            } else {
              _storeResult(<String, dynamic>{
                'req': req,
                'ok': false,
                'error': error,
                'required_level': bought?['required_level'],
                'coins': state.coins,
                'name': itemName,
              });
            }
          }
        case 'send':
          if (itemId.isEmpty) {
            _storeResult(<String, dynamic>{
              'req': req,
              'ok': false,
              'error': 'no_item',
            });
            return;
          }
          final String? recipient = await _askStoreRecipient(itemName);
          if (recipient == null || recipient.isEmpty || !mounted) return;
          if (recipient == state.userId || recipient == state.customVipId) {
            _storeResult(<String, dynamic>{
              'req': req,
              'ok': false,
              'error': 'self_recipient',
            });
            return;
          }
          final bool confirm = await _confirmStoreSend(itemName, recipient);
          if (!confirm || !mounted) return;
          final Map<String, dynamic>? sent = await state.backend
              .purchaseCosmetic(
                userId: state.userId,
                itemId: itemId,
                recipientUserId: recipient,
              );
          await state.refreshWallet(notify: false);
          _storeResult(<String, dynamic>{
            'req': req,
            'ok': sent?['ok'] == true,
            'error': sent?['ok'] == true
                ? null
                : (sent?['error'] ?? 'failed').toString(),
            'required_level': sent?['required_level'],
            'coins': state.coins,
            'recipient': recipient,
            'name': itemName,
          });
      }
    } catch (_) {
      _storeResult(<String, dynamic>{
        'req': req,
        'ok': false,
        'error': 'failed',
      });
    }
  }

  void _gameResult(Map<String, dynamic> result) {
    if (!mounted) return;
    final String payload = jsonEncode(result);
    _controller?.runJavaScript(
      'window.__dvxGameResult && window.__dvxGameResult($payload);',
    );
  }

  Future<void> _handleGameMessage(String raw) async {
    final AppState? state = widget.state;
    if (state == null ||
        !state.isAuthenticated ||
        !state.backendConnected ||
        state.userId.trim().isEmpty) {
      _gameResult(<String, dynamic>{'ok': false, 'error': 'login_required'});
      return;
    }
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      _gameResult(<String, dynamic>{'ok': false, 'error': 'invalid_request'});
      return;
    }
    final String req = (msg['req'] ?? '').toString();
    final String action = (msg['action'] ?? '').toString();
    if (req.isEmpty || req.length > 80) {
      _gameResult(<String, dynamic>{
        'req': req,
        'ok': false,
        'error': 'invalid_request',
      });
      return;
    }
    final bool girls = widget.page == H5Page.girlsParty;
    final bool greedy = widget.page == H5Page.greedyGirl;
    final bool aviator = widget.page == H5Page.aviator;
    final bool lucky = widget.page == H5Page.lucky777;
    final bool megaWheel = widget.page == H5Page.megaWheel;
    final bool dragonTiger = widget.page == H5Page.dragonTiger;
    if (!girls &&
        !greedy &&
        !aviator &&
        !lucky &&
        !megaWheel &&
        !dragonTiger) {
      return;
    }
    // Lucky 777 / Mega Wheel ke apne actions sirf unhi pages par,
    // aur un pages par dusre games ke actions nahi chalenge (galat
    // game ka backend call kabhi nahi jayega). Dono ke action naam
    // ek jaise hain, backend call page se decide hota hai.
    const Set<String> spinActions = <String>{
      'balance',
      'state',
      'spin',
      'my_spins',
      'open_recharge',
    };
    final bool spinGame = lucky || megaWheel;
    // Dragon Tiger ke apne actions sirf usi page par; spin
    // actions wahan nahi, deal actions spin pages par nahi.
    const Set<String> dealActions = <String>{
      'balance',
      'state',
      'deal',
      'my_deals',
      'open_recharge',
    };
    // balance sab games ka shared action hai; baaki spin/deal
    // actions sirf apni page par, un pages par sirf wahi.
    if ((spinGame && !spinActions.contains(action)) ||
        (dragonTiger && !dealActions.contains(action)) ||
        (!spinGame &&
            !dragonTiger &&
            action != 'balance' &&
            (spinActions.contains(action) ||
                dealActions.contains(action)))) {
      _gameResult(<String, dynamic>{
        'req': req,
        'ok': false,
        'error': 'unsupported_action',
      });
      return;
    }
    try {
      Map<String, dynamic>? result;
      switch (action) {
        case 'balance':
          unawaited(state.refreshWallet(notify: false));
          result = <String, dynamic>{'ok': true, 'coins': state.coins};
          break;
        case 'round':
          result = aviator
              ? await state.backend.aviatorRound()
              : girls
              ? await state.backend.fruitPartyRound()
              : await state.backend.greedyGirlRound();
          break;
        case 'my_bets':
          result = aviator
              ? await state.backend.aviatorMyBets()
              : girls
              ? await state.backend.fruitPartyMyBets()
              : await state.backend.greedyGirlMyBets();
          break;
        case 'history':
          result = aviator
              ? await state.backend.aviatorHistory()
              : girls
              ? await state.backend.fruitPartyHistory()
              : await state.backend.greedyGirlHistory();
          break;
        case 'cashout':
          if (!aviator) {
            result = <String, dynamic>{
              'ok': false,
              'error': 'unsupported_action',
            };
            break;
          }
          final String cashoutRequestId = (msg['request_id'] ?? '')
              .toString();
          if (cashoutRequestId.isEmpty || cashoutRequestId.length > 80) {
            result = <String, dynamic>{'ok': false, 'error': 'invalid_bet'};
            break;
          }
          result = await state.backend.aviatorCashout(
            requestId: cashoutRequestId,
          );
          if (result?['ok'] == true) {
            final serverCoins = int.tryParse(
              (result?['coins'] ?? result?['balance'] ?? '').toString(),
            );
            if (serverCoins != null) {
              state.setCoinBalance(serverCoins);
            }
            unawaited(state.refreshWallet(notify: false));
            if (serverCoins != null) {
              result = <String, dynamic>{...result!, 'coins': state.coins};
            }
          }
          break;
        case 'bet':
          if (aviator) {
            final int? aviatorAmount = int.tryParse(
              (msg['amount'] ?? '').toString(),
            );
            final String aviatorRequestId = (msg['request_id'] ?? '')
                .toString();
            final Object? rawAutoCashout = msg['auto_cashout'];
            final num? autoCashout = rawAutoCashout is num
                ? rawAutoCashout
                : num.tryParse((rawAutoCashout ?? '').toString());
            if (aviatorAmount == null ||
                aviatorAmount <= 0 ||
                aviatorRequestId.isEmpty ||
                aviatorRequestId.length > 80 ||
                (rawAutoCashout != null && autoCashout == null)) {
              result = <String, dynamic>{'ok': false, 'error': 'invalid_bet'};
              break;
            }
            result = await state.backend.aviatorBet(
              amount: aviatorAmount,
              requestId: aviatorRequestId,
              autoCashout: autoCashout,
            );
            if (result?['ok'] == true) {
              final serverCoins = int.tryParse(
                (result?['coins'] ?? result?['balance'] ?? '').toString(),
              );
              if (serverCoins != null) {
                state.setCoinBalance(serverCoins);
              } else {
                state.setCoinBalance(state.coins - aviatorAmount);
              }
              unawaited(state.refreshWallet(notify: false));
              result = <String, dynamic>{...result!, 'coins': state.coins};
            }
            break;
          }
          final String key = (msg['key'] ?? '').toString();
          final int? amount = int.tryParse((msg['amount'] ?? '').toString());
          final String requestId = (msg['request_id'] ?? '').toString();
          const List<String> girlKeys = <String>[
            'lemon',
            'raspberry',
            'kiwi',
            'plum',
            'banana',
            'strawberry',
            'watermelon',
            'cherry',
          ];
          const List<String> foodKeys = <String>[
            'tomato',
            'broccoli',
            'cucumber',
            'carrot',
            'hotdog',
            'corn',
            'lettuce',
            'skewer',
          ];
          final List<String> validKeys = girls ? girlKeys : foodKeys;
          final int maxBet = girls ? 125000 : 31250;
          if (!validKeys.contains(key) ||
              amount == null ||
              amount <= 0 ||
              amount > maxBet ||
              requestId.isEmpty ||
              requestId.length > 80) {
            result = <String, dynamic>{'ok': false, 'error': 'invalid_bet'};
            break;
          }
          result = girls
              ? await state.backend.fruitPartyBet(
                  userId: state.userId,
                  fruitKey: key,
                  amount: amount,
                  requestId: requestId,
                )
              : await state.backend.greedyGirlBet(
                  userId: state.userId,
                  foodKey: key,
                  amount: amount,
                  requestId: requestId,
                );
          if (result?['ok'] == true) {
            final serverCoins = int.tryParse(
              (result?['coins'] ?? result?['balance'] ?? '').toString(),
            );
            if (serverCoins != null) {
              state.setCoinBalance(serverCoins);
            } else {
              state.setCoinBalance(state.coins - amount);
            }
            unawaited(state.refreshWallet(notify: false));
            result = <String, dynamic>{...result!, 'coins': state.coins};
          }
          break;
        case 'state':
          // Backend reply as-is H5 ko jata hai (koi field badla
          // ya joda nahi jata).
          result = dragonTiger
              ? await state.backend.dragonTigerState()
              : megaWheel
              ? await state.backend.megaWheelState()
              : await state.backend.lucky777State();
          break;
        case 'my_spins':
          result = megaWheel
              ? await state.backend.megaWheelMySpins()
              : await state.backend.lucky777MySpins();
          break;
        case 'spin':
          final int? spinAmount = int.tryParse(
            (msg['amount'] ?? '').toString(),
          );
          final String spinRequestId = (msg['request_id'] ?? '').toString();
          if (spinAmount == null ||
              spinAmount <= 0 ||
              spinRequestId.isEmpty ||
              spinRequestId.length > 80) {
            result = <String, dynamic>{'ok': false, 'error': 'invalid_spin'};
            break;
          }
          result = megaWheel
              ? await state.backend.megaWheelSpin(
                  amount: spinAmount,
                  requestId: spinRequestId,
                )
              : await state.backend.lucky777Spin(
                  amount: spinAmount,
                  requestId: spinRequestId,
                );
          if (result?['ok'] == true) {
            // App ka wallet live rakho; H5 ko backend reply
            // as-is hi jayega, usme kuch overwrite nahi hota.
            final serverCoins = int.tryParse(
              (result?['coins'] ?? result?['balance'] ?? '').toString(),
            );
            if (serverCoins != null) {
              state.setCoinBalance(serverCoins);
            }
            unawaited(state.refreshWallet(notify: false));
          }
          break;
        case 'my_deals':
          result = await state.backend.dragonTigerMyDeals();
          break;
        case 'deal':
          final int? dealAmount = int.tryParse(
            (msg['amount'] ?? '').toString(),
          );
          final String dealChoice = (msg['choice'] ?? '').toString().trim();
          final String dealRequestId = (msg['request_id'] ?? '').toString();
          // Tinni bet 200 se start — app bhi min 200 validate
          // karta hai, backend/H5 amounts bhi wahi se.
          if (dealAmount == null ||
              dealAmount < 200 ||
              dealChoice.isEmpty ||
              dealChoice.length > 20 ||
              dealRequestId.isEmpty ||
              dealRequestId.length > 80) {
            result = <String, dynamic>{'ok': false, 'error': 'invalid_deal'};
            break;
          }
          result = await state.backend.dragonTigerDeal(
            amount: dealAmount,
            choice: dealChoice,
            requestId: dealRequestId,
          );
          if (result?['ok'] == true) {
            final serverCoins = int.tryParse(
              (result?['coins'] ?? result?['balance'] ?? '').toString(),
            );
            if (serverCoins != null) {
              state.setCoinBalance(serverCoins);
            }
            unawaited(state.refreshWallet(notify: false));
          }
          break;
        case 'open_recharge':
          // Recharge page DIRECT niche se bottom-sheet popup ki
          // tarah khulta hai — full page nahi, beech me koi
          // confirm/popup nahi. Sheet band hone par wallet
          // refresh karke naya balance H5 ko mil jata hai.
          if (mounted) {
            await NavGuard.showSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (sheetContext) => SizedBox(
                height: MediaQuery.sizeOf(sheetContext).height * 0.85,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                  child: RechargeScreen(state: state),
                ),
              ),
            );
          }
          await state.refreshWallet(notify: false);
          result = <String, dynamic>{'ok': true, 'coins': state.coins};
          break;
        default:
          result = <String, dynamic>{
            'ok': false,
            'error': 'unsupported_action',
          };
      }
      _gameResult(<String, dynamic>{
        'req': req,
        if (result != null) ...result,
        'ok': result != null && result['ok'] != false,
        if (result == null) 'error': 'server_unavailable',
      });
    } catch (_) {
      _gameResult(<String, dynamic>{
        'req': req,
        'ok': false,
        'error': 'request_failed',
      });
    }
  }

  Future<String?> _askStoreRecipient(String itemName) async {
    final TextEditingController controller = TextEditingController();
    final String? recipient = await NavGuard.showPopup<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Send $itemName'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Recipient Tinni Star ID',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    return recipient;
  }

  Future<bool> _confirmStoreSend(String itemName, String recipient) async {
    final bool? confirm = await NavGuard.showPopup<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm gift'),
        content: Text('Send $itemName to $recipient?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    return confirm == true;
  }

  @override
  Widget build(BuildContext context) {
    // No WebView platform (flutter test): show nothing; the caller was
    // already told via onLoadError and falls back (Party page -> native
    // carousel).
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    if (!widget.horizontalGestures) {
      return WebViewWidget(controller: controller);
    }
    // Banner carousels (T5, 2026-12-11): horizontal drags must reach the
    // H5 swipe handler. webview_flutter's default recognizers are
    // vertical-only, and the Party tabs sit in a PageView (Party = page
    // 0), so a rightward drag is held by the PageView and never reaches
    // the page — swipe LEFT works, swipe RIGHT does not.
    // Eager (v2): a HorizontalDragGestureRecognizer still races the
    // PageView's own horizontal recognizer in the arena and loses ~half
    // the time (3/7 on the emulator). Eager claims the gesture on
    // pointer down, so every touch on the banner reaches the WebView.
    return WebViewWidget(
      controller: controller,
      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
        Factory<OneSequenceGestureRecognizer>(
          () => EagerGestureRecognizer(),
        ),
      },
    );
  }
}

/// A bare WebView that loads any URL. Generic infrastructure for opening a
/// web page by address — no page-specific logic, no JS bridge, no title.
/// Use it when a page lives entirely on the web (H5) and the app only has
/// to show it.
class GenericWebView extends StatefulWidget {
  const GenericWebView({super.key, required this.url, this.onLoadError});

  final String url;
  final VoidCallback? onLoadError;

  @override
  State<GenericWebView> createState() => GenericWebViewState();
}

class GenericWebViewState extends State<GenericWebView> {
  late final WebViewController _controller;
  bool _failed = false;
  // H5 overlay page (Fix A2): show a spinner until the page finishes loading,
  // so the overlay is never a blank box while the H5 + SVGA load.
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted && _loading) setState(() => _loading = false);
          },
          onWebResourceError: (WebResourceError error) {
            if (mounted && _loading) setState(() => _loading = false);
            if (error.isForMainFrame == true && !_failed) {
              _failed = true;
              widget.onLoadError?.call();
            }
          },
        ),
      );
    _controller.loadRequest(Uri.parse(widget.url));
  }

  @override
  void didUpdateWidget(GenericWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _failed = false;
      _loading = true;
      _controller.loadRequest(Uri.parse(widget.url));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (_loading)
          Container(
            color: Colors.black.withValues(alpha: 0.35),
            child: const Center(
              child: CircularProgressIndicator(color: Color(0xFFFFD76A)),
            ),
          ),
      ],
    );
  }
}

/// A full-screen WebView that opens one H5 page.
///
/// If the page fails to load, [onLoadError] fires so the caller can fall
/// back to the native screen (the bundled app version is kept as backup).
class H5WebViewScreen extends StatefulWidget {
  const H5WebViewScreen({
    super.key,
    required this.page,
    this.onLoadError,
    this.state,
    this.queryParams,
    this.onBannersMessage,
    this.onEventBannersMessage,
    this.onRankingMessage,
  });

  final H5Page page;
  final VoidCallback? onLoadError;
  final AppState? state;

  /// Extra query params for the page (e.g. event/name/img for the
  /// room events page).
  final Map<String, String>? queryParams;

  /// Banner taps from the page (DvxBanners channel) — the Ludo board
  /// posts `{action:'open', target:'room', roomId}` for its banner.
  final ValueChanged<Map<String, dynamic>>? onBannersMessage;

  /// Room events messages from the page (DvxEventBanners channel) —
  /// the events page posts `{action:'close'}` from its X button.
  final ValueChanged<Map<String, dynamic>>? onEventBannersMessage;

  /// Ranking row taps from the page (DvxRanking channel) —
  /// `{action:'openRoom'|'openProfile', ...}`.
  final ValueChanged<Map<String, dynamic>>? onRankingMessage;

  @override
  State<H5WebViewScreen> createState() => _H5WebViewScreenState();
}

class _H5WebViewScreenState extends State<H5WebViewScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(H5Urls.titleFor(widget.page))),
      body: H5WebView(
        page: widget.page,
        onLoadError: widget.onLoadError,
        state: widget.state,
        queryParams: widget.queryParams,
        onBannersMessage: widget.onBannersMessage,
        onEventBannersMessage: widget.onEventBannersMessage,
        onRankingMessage: widget.onRankingMessage,
      ),
    );
  }
}

/// Opens an H5 page full-screen; if the page itself fails to load,
/// pops it and opens the native screen instead — the bundled app
/// version is kept as backup (the H5WebViewScreen.onLoadError
/// contract). The H5 page is the primary view; the native screen is
/// only the fallback, never the other way round.
Future<void> openH5WithNativeFallback({
  required BuildContext context,
  required H5Page page,
  required AppState state,
  Map<String, String>? queryParams,
  required WidgetBuilder fallback,
}) async {
  var failed = false;
  await NavGuard.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (h5Context) => H5WebViewScreen(
        page: page,
        state: state,
        queryParams: queryParams,
        onLoadError: () {
          failed = true;
          if (h5Context.mounted) Navigator.of(h5Context).pop();
        },
      ),
    ),
  );
  if (failed && context.mounted) {
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(builder: fallback),
    );
  }
}
