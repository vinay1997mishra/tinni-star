import 'package:material_ui/material_ui.dart';
import '../core/nav_guard.dart';

import '../app/app_state.dart';
import '../h5/h5_page.dart';
import '../ui/tinni_style.dart';

class GamesScreen extends StatefulWidget {
  const GamesScreen({
    super.key,
    required this.state,
    this.roomId,
    this.onFruitParty,
    this.onGreedyGirl,
    this.onAviator,
    this.onLucky777,
    this.onMegaWheel,
    this.onDragonTiger,
    this.roomOwnerUserId,
    this.onGameRoom,
    this.onToggleMic,
    this.micOn,
    this.hasMicSeat,
    this.onOpenRoom,
  });

  final AppState state;
  final String? roomId;
  final VoidCallback? onFruitParty;
  final VoidCallback? onGreedyGirl;
  final VoidCallback? onAviator;
  final VoidCallback? onLucky777;
  final VoidCallback? onMegaWheel;
  final VoidCallback? onDragonTiger;
  final String? roomOwnerUserId;
  final VoidCallback? onGameRoom;
  final Future<void> Function()? onToggleMic;
  final bool Function()? micOn;
  final bool Function()? hasMicSeat;

  /// Ludo banner room tap: caller closes the games sheet and leaves
  /// the current room for [roomId] (no second confirm dialog).
  final ValueChanged<String>? onOpenRoom;

  @override
  State<GamesScreen> createState() => _GamesScreenState();
}

class _GamesScreenState extends State<GamesScreen> {
  Future<void> _openOnlineLudo({
    required int playerCount,
    String? colorPair,
  }) async {
    // GCloud Ludo board (2026-12-11): the shared H5 board on GCS,
    // with the live GCloud API + this room + this user. The player
    // count / colour pair picked above actually reach the board now
    // (they used to be dropped — the board always opened default).
    final roomId = widget.roomId?.trim() ?? '';
    var bannerRoomHandled = false;
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (ludoContext) => H5WebViewScreen(
          page: H5Page.ludo,
          state: widget.state,
          onBannersMessage: (msg) {
            if (bannerRoomHandled) return;
            if ((msg['action'] ?? '').toString() != 'open') return;
            if ((msg['target'] ?? '').toString() != 'room') return;
            final targetRoomId = (msg['roomId'] ?? '').toString().trim();
            if (targetRoomId.isEmpty) return;
            bannerRoomHandled = true;
            if (ludoContext.mounted) Navigator.of(ludoContext).pop();
            widget.onOpenRoom?.call(targetRoomId);
          },
          queryParams: <String, String>{
            if (roomId.isNotEmpty) 'room': roomId,
            'player_count': playerCount.toString(),
            if (colorPair != null && colorPair.isNotEmpty)
              'color_pair': colorPair,
          },
        ),
      ),
    );
  }

  /// GCloud Chess lobby (2026-12-11): lobby first (type + variant +
  /// Random/Invite), the board opens from there. Same shared H5 +
  /// live GCloud API as Ludo.
  Future<void> _openChess() async {
    final roomId = widget.roomId?.trim() ?? '';
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => H5WebViewScreen(
          page: H5Page.chessLobby,
          state: widget.state,
          queryParams: <String, String>{if (roomId.isNotEmpty) 'room': roomId},
        ),
      ),
    );
  }

  /// GCloud Uno lobby (2026-12-11): lobby first (Create / Random /
  /// Join by code), the board opens from there. Same shared H5 +
  /// live GCloud API as Ludo.
  Future<void> _openUno() async {
    final roomId = widget.roomId?.trim() ?? '';
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => H5WebViewScreen(
          page: H5Page.unoLobby,
          state: widget.state,
          queryParams: <String, String>{if (roomId.isNotEmpty) 'room': roomId},
        ),
      ),
    );
  }

  /// Aviator (2026-12-13): shared H5 page, bridge driven — full
  /// screen khulta hai jab room ke bahar se aaye; room ke andar
  /// onAviator overlay kholta hai (Greedy Girl jaisa).
  Future<void> _openAviator() async {
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            H5WebViewScreen(page: H5Page.aviator, state: widget.state),
      ),
    );
  }

  /// Girls Party (2026-12-14): ek hi entry — naya H5 direct-GCS;
  /// purana native duplicate screen games list se nahi khulega.
  /// Room ke andar onFruitParty overlay kholta hai.
  Future<void> _openGirlsParty() async {
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            H5WebViewScreen(page: H5Page.girlsParty, state: widget.state),
      ),
    );
  }

  /// Greedy Girl (2026-12-14): naya red H5 design direct-GCS se;
  /// purana native green food screen games list se nahi khulega.
  /// Room ke andar onGreedyGirl overlay kholta hai (Aviator jaisa).
  Future<void> _openGreedyGirl() async {
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            H5WebViewScreen(page: H5Page.greedyGirl, state: widget.state),
      ),
    );
  }

  /// Lucky 777 (2026-12-14): Aviator jaisi H5 page, bridge
  /// driven — full screen khulta hai jab room ke bahar se aaye;
  /// room ke andar onLucky777 overlay kholta hai.
  Future<void> _openLucky777() async {
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            H5WebViewScreen(page: H5Page.lucky777, state: widget.state),
      ),
    );
  }

  /// Mega Wheel (2026-12-14): Lucky 777 jaisi H5 page, bridge
  /// driven — full screen khulta hai jab room ke bahar se aaye;
  /// room ke andar onMegaWheel overlay kholta hai.
  Future<void> _openMegaWheel() async {
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            H5WebViewScreen(page: H5Page.megaWheel, state: widget.state),
      ),
    );
  }

  /// Dragon Tiger (2026-12-14): Mega Wheel jaisi H5 page, bridge
  /// driven — full screen khulta hai jab room ke bahar se aaye;
  /// room ke andar onDragonTiger overlay kholta hai.
  Future<void> _openDragonTiger() async {
    await NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            H5WebViewScreen(page: H5Page.dragonTiger, state: widget.state),
      ),
    );
  }

  /// 2-player cross-pair choice: Red vs Yellow or Blue vs Green.
  Future<void> _pickOnlinePair() async {
    final pair = await NavGuard.showSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('ludo-pair-red-yellow'),
              leading: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(radius: 10, backgroundColor: Color(0xFFE5484D)),
                  SizedBox(width: 4),
                  CircleAvatar(radius: 10, backgroundColor: Color(0xFFF2C94C)),
                ],
              ),
              title: const Text('Red vs Yellow'),
              subtitle: const Text('Cross — top-left vs bottom-right'),
              onTap: () => Navigator.pop(sheetContext, 'red-yellow'),
            ),
            ListTile(
              key: const Key('ludo-pair-blue-green'),
              leading: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(radius: 10, backgroundColor: Color(0xFF3C82F6)),
                  SizedBox(width: 4),
                  CircleAvatar(radius: 10, backgroundColor: Color(0xFF31B46C)),
                ],
              ),
              title: const Text('Blue vs Green'),
              subtitle: const Text('Cross — bottom-left vs top-right'),
              onTap: () => Navigator.pop(sheetContext, 'blue-green'),
            ),
          ],
        ),
      ),
    );
    if (pair == null || !mounted) return;
    await _openOnlineLudo(playerCount: 2, colorPair: pair);
  }

  Future<void> _openLudo() async {
    final roomId = widget.roomId?.trim() ?? '';
    // Demo/local game nahi (2026-12-14): bina room ke bhi asal
    // online Ludo lobby khulega, phone-pass local game nahi.
    if (roomId.isEmpty) {
      await NavGuard.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              H5WebViewScreen(page: H5Page.ludoLobby, state: widget.state),
        ),
      );
      return;
    }
    // In a room: online Ludo, pick 2 or 4 players first.
    final count = await NavGuard.showSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('ludo-online-2p'),
              leading: const Text('👥', style: TextStyle(fontSize: 28)),
              title: const Text('2 Players'),
              subtitle: const Text('Cross pair — pick Red-Yellow or Blue-Green'),
              onTap: () => Navigator.pop(sheetContext, 2),
            ),
            ListTile(
              key: const Key('ludo-online-4p'),
              leading: const Text('👥👥', style: TextStyle(fontSize: 28)),
              title: const Text('4 Players'),
              subtitle: const Text('Red, Green, Yellow, Blue'),
              onTap: () => Navigator.pop(sheetContext, 4),
            ),
          ],
        ),
      ),
    );
    if (count == null || !mounted) return;
    if (count == 2) {
      await _pickOnlinePair();
      return;
    }
    await _openOnlineLudo(playerCount: 4);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.state,
    builder: (context, _) => TinniBackground(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Games',
            style: TextStyle(
              color: TinniPalette.gold,
              fontSize: 27,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          Card(
            child: ListTile(
              key: const Key('open-fruit-party'),
              leading: const Text('🍒', style: TextStyle(fontSize: 34)),
              title: const Text(
                'GIRLS PARTY',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: const Text(
                '21s rounds • Silver & Gold Lucky • last 7 results',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap:
                  widget.onFruitParty ?? _openGirlsParty,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('open-greedy-girl'),
              leading: const Text('👩🏻‍🎤', style: TextStyle(fontSize: 32)),
              title: const Text(
                'GREEDY GIRL',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: const Text(
                '30s rounds • 12/21/32/58 multipliers • server results',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap:
                  widget.onGreedyGirl ?? _openGreedyGirl,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('open-aviator'),
              leading: const Text('✈️', style: TextStyle(fontSize: 32)),
              title: const Text(
                'AVIATOR',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: const Text(
                'Crash multiplier • cash out before it flies away',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: widget.onAviator ?? _openAviator,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('open-lucky777'),
              leading: const Text('🎰', style: TextStyle(fontSize: 32)),
              title: const Text(
                'LUCKY 777',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: const Text(
                'Slot spin • match the reels and win coins',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: widget.onLucky777 ?? _openLucky777,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('open-megawheel'),
              leading: const Text('🎡', style: TextStyle(fontSize: 32)),
              title: const Text(
                'MEGA WHEEL',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: const Text(
                'Spin the wheel • land on a multiplier and win coins',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: widget.onMegaWheel ?? _openMegaWheel,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('open-dragontiger'),
              leading: const Text('🐉', style: TextStyle(fontSize: 32)),
              title: const Text(
                'DRAGON TIGER',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: const Text(
                'Dragon vs Tiger • pick a side and win coins',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: widget.onDragonTiger ?? _openDragonTiger,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('convert-current-room-to-game'),
              leading: const Icon(
                Icons.sports_esports_rounded,
                size: 32,
                color: TinniPalette.brightGold,
              ),
              title: const Text('Use this room as Game Room'),
              subtitle: const Text(
                'Convert this room in place — no second room is created.',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: widget.onGameRoom,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const Text('🎲', style: TextStyle(fontSize: 32)),
              title: const Text('Ludo'),
              subtitle: const Text(
                'Free 2 or 4-player game • room mic stays active',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _openLudo,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('open-chess'),
              leading: const Text('♞', style: TextStyle(fontSize: 32)),
              title: const Text('Chess'),
              subtitle: const Text('Classical • Blitz • Rapid • 6 variants'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _openChess,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              key: const Key('open-uno'),
              leading: const Text('🃏', style: TextStyle(fontSize: 32)),
              title: const Text('Uno'),
              subtitle: const Text('Create • Random match • Join by code'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _openUno,
            ),
          ),
        ],
      ),
    ),
  );
}
