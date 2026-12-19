import 'dart:async';

import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

/// Server-authoritative game view. All legal moves, dice and results are
/// validated by the V14 database engine; the client only renders and submits intents.
class GameRoomPlayPage extends StatefulWidget {
  final String roomCode;
  final String title;
  final IconData icon;
  final String? gameType;
  const GameRoomPlayPage({
    super.key,
    required this.roomCode,
    required this.title,
    required this.icon,
    this.gameType,
  });
  @override
  State<GameRoomPlayPage> createState() => _GameRoomPlayPageState();
}

class _GameRoomPlayPageState extends State<GameRoomPlayPage> with WidgetsBindingObserver {
  Timer? _timer;
  Map<String, dynamic>? _payload;
  bool _loading = true;
  bool _busy = false;
  bool _refreshRunning = false;
  String? _error;
  String? _selectedChessSquare;
  int? _selectedBackgammonPoint;
  int retrySeconds = 3;
  DateTime? _nextRetryAt;

  Map<String, dynamic> get _state =>
      Map<String, dynamic>.from((_payload?['state'] as Map?) ?? const {});
  String get _type => '${_payload?['game_type'] ?? widget.gameType ?? ''}';
  bool get _engineStagingAllowed =>
      !{'chess', 'backgammon'}.contains(_type) ||
      (AppConfig.useSupabase &&
          AppConfig.isStaging &&
          AppConfig.batch4ServicesEnabled);
  List<Map<String, dynamic>> get _players =>
      ((_payload?['players'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
  int? get _mySeat {
    final id = PlatformServices.currentUserId;
    for (final p in _players) {
      if ('${p['user_id']}' == id) return (p['seat'] as num?)?.toInt();
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    _timer?.cancel();
    final now = DateTime.now();
    final retryAt = _nextRetryAt;
    final delay = retryAt == null
        ? const Duration(seconds: 3)
        : (retryAt.isAfter(now) ? retryAt.difference(now) : Duration.zero);
    _timer = Timer(delay, () async {
      await _refresh(showLoading: false);
      if (mounted) _scheduleRefresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _timer?.cancel();
      retrySeconds = 3;
      _nextRetryAt = null;
      unawaited(_refresh(showLoading: false));
      _scheduleRefresh();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool showLoading = true}) async {
    if (_busy || _refreshRunning) return;
    if (!_engineStagingAllowed) {
      if (mounted) {
        setState(() {
          _error = 'شطرنج و تخته‌نرد فقط در Staging و پس از فعال‌سازی هر دو Feature Flag قابل اجرا هستند.';
          _loading = false;
        });
      }
      return;
    }
    _refreshRunning = true;
    if (showLoading && mounted) setState(() => _loading = true);
    try {
      final data = await PlatformServices.getGameStateV14(widget.roomCode);
      retrySeconds = 3;
      _nextRetryAt = null;
      if (mounted) {
        setState(() {
          _payload = data;
          _error = null;
        });
      }
    } catch (e) {
      _nextRetryAt = DateTime.now().add(Duration(seconds: retrySeconds));
      retrySeconds = (retrySeconds * 2).clamp(3, 30).toInt();
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      _refreshRunning = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendly(Object e) {
    final s = e.toString().toLowerCase();
    if (s.contains('batch4_disabled')) return 'موتور بازی هنوز در Feature Flag سروری Staging فعال نشده است.';
    if (s.contains('room membership') || s.contains('room_membership_required'))
      return 'این حساب عضو اتاق نیست؛ با کد اتاق دوباره وارد شو.';
    if (s.contains('room not found') || s.contains('room_not_found')) return 'اتاق پیدا نشد یا بسته شده است.';
    if (s.contains('wait for another player') || s.contains('wait_for_another_player'))
      return 'برای شروع بازی منتظر بازیکن دیگری بمان.';
    if (s.contains('not your turn') || s.contains('not_your_turn')) return 'الان نوبت تو نیست.';
    if (s.contains('cell already used') || s.contains('cell_already_used'))
      return 'این خانه قبلاً انتخاب شده است.';
    if (s.contains('chess_illegal_move')) return 'این حرکت با قوانین شطرنج سازگار نیست.';
    if (s.contains('backgammon_illegal_move')) return 'این حرکت با قوانین تخته‌نرد سازگار نیست.';
    if (s.contains('backgammon_must_maximize_dice')) return 'باید بیشترین تعداد تاس ممکن را بازی کنی.';
    if (s.contains('backgammon_must_use_higher_die')) return 'در این وضعیت باید از تاس بزرگ‌تر استفاده کنی.';
    if (s.contains('bar_must_enter_first')) return 'ابتدا باید مهره‌های روی بار را وارد بازی کنی.';
    if (s.contains('die_not_available')) return 'این تاس دیگر برای حرکت در دسترس نیست.';
    if (s.contains('not your turn') || s.contains('not_your_turn')) return 'الان نوبت تو نیست.';
    if (s.contains('engine not yet available')) return 'موتور این بازی هنوز فعال نشده است.';
    return 'ارتباط با اتاق بازی برقرار نشد. اتصال را بررسی کن و دوباره تلاش کن.';
  }

  Future<void> _action(Map<String, dynamic> action) async {
    if (_busy) return;
    if (!_engineStagingAllowed) {
      if (mounted) {
        setState(() => _error = 'این موتور بازی در محیط فعلی فعال نیست.');
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _selectedChessSquare = null;
      _selectedBackgammonPoint = null;
    });
    try {
      final data = await PlatformServices.submitGameActionV14(
        roomCode: widget.roomCode,
        action: action,
      );
      if (mounted) setState(() => _payload = data);
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh(showLoading: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final status = '${state['status'] ?? 'loading'}';
    final turn = (state['current_seat'] as num?)?.toInt();
    final myTurn = status == 'active' && turn != null && turn == _mySeat;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        actions: [
          IconButton(
            onPressed: _loading ? null : () => _refresh(),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تازه‌سازی',
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: PatoghTheme.brandGradient,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                children: [
                  Icon(widget.icon, size: 32, color: Colors.white),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'کد اتاق ${widget.roomCode} • ${_statusLabel(status)}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_loading && _payload == null)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
            if (_error != null) _message(_error!, error: true),
            if (_payload != null) ...[
              _playersPanel(turn),
              const SizedBox(height: 16),
              if (_type == 'tic_tac_toe') _ticTacToe(state, myTurn && !_busy),
              if (_type == 'snakes_ladders')
                _snakesLadders(state, myTurn && !_busy),
              if (_type == 'chess') _chess(state, myTurn && !_busy),
              if (_type == 'backgammon') _backgammon(state, myTurn && !_busy),
              if (status == 'engine_unavailable')
                _message('موتور قوانین این بازی روی سرور نصب نشده است؛ Migration مربوط را بررسی کن.'),
              if (status == 'waiting')
                _message(
                  'برای شروع بازی باید حداقل یک بازیکن دیگر وارد اتاق شود.',
                ),
              if (status == 'draw') _message('بازی مساوی شد. نتیجه: ${state['result'] ?? 'مساوی'}.'),
              if (status == 'won') _message('بازی تمام شد؛ برنده صندلی ${state['winner_seat']} است. ${state['result'] == 'checkmate' ? 'کیش و مات' : state['result'] == 'resignation' ? 'تسلیم' : ''}'),
              if (status == 'active' && (_type == 'chess' || _type == 'backgammon') && state['draw_offer_seat'] != null && (state['draw_offer_seat'] as num).toInt() != _mySeat)
                Row(children: [
                  Expanded(child: FilledButton(onPressed: _busy ? null : () => _action({'type': 'accept_draw'}), child: const Text('پذیرش مساوی'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton(onPressed: _busy ? null : () => _action({'type': 'decline_draw'}), child: const Text('رد پیشنهاد'))),
                ]),
              if (status == 'active' && (_type == 'chess' || _type == 'backgammon') && _mySeat != null && state['draw_offer_seat'] == null)
                Wrap(spacing: 8, children: [
                  TextButton(onPressed: _busy ? null : () => _action({'type': 'offer_draw'}), child: const Text('پیشنهاد مساوی')),
                  TextButton(onPressed: _busy ? null : () => _confirmResign(), child: const Text('تسلیم شدن')),
                ]),
              if (status == 'active' && !myTurn)
                _message(
                  'نوبت بازیکن صندلی $turn است. وضعیت هر سه ثانیه تازه می‌شود.',
                ),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
            ],
            const SizedBox(height: 10),
            _message(
              'وضعیت بازی از سرور خوانده می‌شود؛ حرکت‌ها باید از طرف سرور تأیید شوند.',
            ),
          ],
        ),
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
    'active' => 'در حال بازی',
    'waiting' => 'منتظر بازیکن',
    'won' => 'پایان بازی',
    'draw' => 'مساوی',
    'engine_unavailable' => 'موتور فعال نیست',
    _ => 'در حال دریافت وضعیت',
  };

  Widget _playersPanel(int? turn) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: PatoghTheme.surface,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('بازیکنان', style: TextStyle(fontWeight: FontWeight.w900)),
        ..._players.map((p) {
          final seat = (p['seat'] as num?)?.toInt() ?? 0;
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: seat == turn
                  ? PatoghTheme.teal
                  : PatoghTheme.surface2,
              child: Text('$seat'),
            ),
            title: Text(
              '${p['name'] ?? 'کاربر پاتوق'}${seat == _mySeat ? ' (من)' : ''}',
            ),
            trailing: seat == turn && '${_state['status']}' == 'active'
                ? const Text('نوبت', style: TextStyle(color: PatoghTheme.teal))
                : null,
          );
        }),
      ],
    ),
  );

  Widget _ticTacToe(Map<String, dynamic> state, bool enabled) {
    final board =
        (state['board'] as List?)?.map((v) => (v as num).toInt()).toList() ??
        List<int>.filled(9, 0);
    return Column(
      children: [
        const Text(
          'دوز',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 12),
        AspectRatio(
          aspectRatio: 1,
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 9,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemBuilder: (context, i) {
              final v = board[i];
              return Material(
                color: PatoghTheme.surface,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: enabled && v == 0 ? () => _action({'cell': i}) : null,
                  child: Center(
                    child: Text(
                      v == 1
                          ? '×'
                          : v == 2
                          ? '○'
                          : '',
                      style: TextStyle(
                        fontSize: 54,
                        fontWeight: FontWeight.w900,
                        color: v == 1 ? PatoghTheme.orange : PatoghTheme.teal,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          enabled
              ? 'نوبت توست؛ یک خانه خالی را انتخاب کن.'
              : 'برای حرکت باید نوبت تو باشد.',
          style: const TextStyle(color: PatoghTheme.muted),
        ),
      ],
    );
  }

  Widget _snakesLadders(Map<String, dynamic> state, bool enabled) {
    final positions =
        (state['positions'] as List?)
            ?.map((v) => (v as num).toInt())
            .toList() ??
        List<int>.filled(4, 0);
    final maxPlayers = (_payload?['max_players'] as num?)?.toInt() ?? 2;
    final dice = state['last_dice'];
    final colors = <Color>[
      PatoghTheme.orange,
      PatoghTheme.teal,
      PatoghTheme.purple,
      const Color(0xFFFFD166),
    ];
    return Column(
      children: [
        const Text(
          'مار و پله',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Text(
          'آخرین تاس: ${dice ?? '—'}',
          style: const TextStyle(color: PatoghTheme.muted),
        ),
        const SizedBox(height: 10),
        AspectRatio(
          aspectRatio: 1,
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 100,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 10,
              crossAxisSpacing: 2,
              mainAxisSpacing: 2,
            ),
            itemBuilder: (context, i) {
              final n = i + 1;
              final seats = <int>[];
              for (var j = 0; j < maxPlayers && j < positions.length; j++) {
                if (positions[j] == n) seats.add(j + 1);
              }
              return Container(
                decoration: BoxDecoration(
                  color: n.isEven ? PatoghTheme.surface : PatoghTheme.surface2,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Stack(
                  children: [
                    Align(
                      alignment: Alignment.topLeft,
                      child: Text(
                        '$n',
                        style: const TextStyle(
                          fontSize: 10,
                          color: PatoghTheme.muted,
                        ),
                      ),
                    ),
                    if (seats.isNotEmpty)
                      Center(
                        child: Wrap(
                          spacing: 1,
                          children: seats
                              .map(
                                (seat) => Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: colors[(seat - 1) % colors.length],
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: enabled ? () => _action({'type': 'roll'}) : null,
          icon: const Icon(Icons.casino_rounded),
          label: const Text('تاس بریز'),
        ),
        const SizedBox(height: 6),
        Text(
          enabled
              ? 'نوبت توست؛ تاس از سمت سرور تولید می‌شود.'
              : 'وقتی نوبت تو برسد، می‌توانی تاس بریزی.',
          style: const TextStyle(color: PatoghTheme.muted),
        ),
      ],
    );
  }

  Future<void> _confirmResign() async {
    final resign = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('پایان دادن به بازی؟'),
        content: const Text('با تأیید، نتیجه بازی به نفع حریف ثبت می‌شود.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('ادامه بازی')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تسلیم می‌شوم')),
        ],
      ),
    );
    if (resign == true) await _action({'type': 'resign'});
  }

  Future<void> _choosePromotion(String from, String to) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('ارتقای سرباز', style: TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Wrap(spacing: 12, children: [
              for (final item in const [('q','وزیر'),('r','رخ'),('b','فیل'),('n','اسب')])
                FilledButton.tonal(onPressed: () => Navigator.pop(sheetContext,item.$1), child: Text(item.$2)),
            ]),
          ]),
        ),
      ),
    );
    if (choice != null) await _action({'type': 'move', 'from': from, 'to': to, 'promotion': choice});
  }

  Widget _chess(Map<String, dynamic> state, bool enabled) {
    final board = Map<String, dynamic>.from((state['board'] as Map?) ?? const {});
    final check = state['in_check'] == true;
    const light = Color(0xFFE9D8B8);
    const dark = Color(0xFF84694F);
    const whitePieces = {'K':'♔','Q':'♕','R':'♖','B':'♗','N':'♘','P':'♙'};
    const blackPieces = {'K':'♚','Q':'♛','R':'♜','B':'♝','N':'♞','P':'♟'};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('شطرنج', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        Text(check ? 'کیش! شاه در معرض حمله است.' : 'حرکت‌ها، قلعه‌رفتن، آن‌پاسان و ارتقای سرباز در سرور بررسی می‌شوند.', style: TextStyle(color: check ? const Color(0xFFEEDCA6) : PatoghTheme.muted, fontSize: 11)),
        const SizedBox(height: 10),
        AspectRatio(
          aspectRatio: 1,
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 64,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
            itemBuilder: (context, index) {
              final row = index ~/ 8;
              final displayFile = index % 8;
              final file = _mySeat == 2 ? 7 - displayFile : displayFile;
              final rank = _mySeat == 2 ? row + 1 : 8 - row;
              final square = '${String.fromCharCode(97 + file)}$rank';
              final piece = '${board[square] ?? ''}';
              final selected = _selectedChessSquare == square;
              final isLight = (file + rank).isEven;
              final isOwn = piece.isNotEmpty && (_mySeat == 1 ? piece == piece.toUpperCase() : piece == piece.toLowerCase());
              final glyph = piece.isEmpty ? '' : (piece == piece.toUpperCase() ? whitePieces[piece.toUpperCase()] : blackPieces[piece.toUpperCase()]) ?? '';
              return Material(
                color: selected ? PatoghTheme.orange : isLight ? light : dark,
                child: InkWell(
                  onTap: !enabled ? null : () {
                    if (_selectedChessSquare == null) {
                      if (isOwn) setState(() => _selectedChessSquare = square);
                      return;
                    }
                    final from = _selectedChessSquare!;
                    if (from == square) {
                      setState(() => _selectedChessSquare = null);
                      return;
                    }
                    if (isOwn) {
                      setState(() => _selectedChessSquare = square);
                      return;
                    }
                    final moving = '${board[from] ?? ''}';
                    final reachesLastRank = moving.toUpperCase() == 'P' && (rank == 8 || rank == 1);
                    if (reachesLastRank) {
                      _choosePromotion(from, square);
                    } else {
                      _action({'type': 'move', 'from': from, 'to': square});
                    }
                  },
                  child: Stack(
                    children: [
                      if (piece.isNotEmpty)
                        Center(child: Text(glyph, style: TextStyle(fontSize: 29, color: piece == piece.toUpperCase() ? Colors.white : const Color(0xFF20263B), shadows: const [Shadow(color: Colors.black54, blurRadius: 2, offset: Offset(1,1))]))),
                      if (displayFile == 0) Positioned(left: 2, top: 1, child: Text('$rank', style: TextStyle(fontSize: 10, color: isLight ? dark : light))),
                      if ((_mySeat == 2 && rank == 8) || (_mySeat != 2 && rank == 1)) Positioned(right: 2, bottom: 0, child: Text(String.fromCharCode(97+file), style: TextStyle(fontSize: 10, color: isLight ? dark : light))),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(enabled ? (_selectedChessSquare == null ? 'مهره خودت را انتخاب کن؛ سپس خانه مقصد را بزن.' : 'مبدأ: $_selectedChessSquare • خانه مقصد را انتخاب کن.') : 'پس از نوبت حریف، صفحه به‌روزرسانی می‌شود.', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
      ],
    );
  }

  Widget _backgammon(Map<String, dynamic> state, bool enabled) {
    final board = (state['board'] as List? ?? const []).map((value) => (value as num).toInt()).toList();
    final bar = (state['bar'] as List? ?? const [0,0]).map((value) => (value as num).toInt()).toList();
    final off = (state['off'] as List? ?? const [0,0]).map((value) => (value as num).toInt()).toList();
    final dice = (state['remaining_dice'] as List? ?? const []).map((value) => (value as num).toInt()).toList();
    final lastRoll = (state['last_roll'] as List? ?? const []).map((value) => (value as num).toInt()).toList();
    final rolled = state['rolled'] == true;
    final mySign = _mySeat == 1 ? 1 : -1;
    final myBar = bar.length > (_mySeat ?? 1)-1 ? bar[(_mySeat ?? 1)-1] : 0;
    final colors = <Color>[PatoghTheme.orange, PatoghTheme.teal];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('تخته‌نرد', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        Text('تاس آخر: ${lastRoll.isEmpty ? '—' : lastRoll.join(' و ')} • بار: ${bar.join(' / ')} • خارج‌شده: ${off.join(' / ')}', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
        const SizedBox(height: 4),
        const Text('صندلی ۱ (نارنجی): حرکت از ۲۴ به ۱ • صندلی ۲ (فیروزه‌ای): حرکت از ۱ به ۲۴', style: TextStyle(color: PatoghTheme.muted, fontSize: 9)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: const Color(0xFF3B2A20), borderRadius: BorderRadius.circular(18)),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 24,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 6, crossAxisSpacing: 4, mainAxisSpacing: 4, childAspectRatio: 0.78),
            itemBuilder: (context, index) {
              final point = index < 12 ? 13 + index : 24 - index;
              final count = board.length >= point ? board[point-1] : 0;
              final own = count * mySign > 0;
              final selected = _selectedBackgammonPoint == point;
              final chips = count.abs();
              return InkWell(
                onTap: !enabled ? null : () {
                  if (myBar > 0) {
                    setState(() => _selectedBackgammonPoint = 0);
                  } else if (_selectedBackgammonPoint == null) {
                    if (own) setState(() => _selectedBackgammonPoint = point);
                  } else if (_selectedBackgammonPoint == point) {
                    setState(() => _selectedBackgammonPoint = null);
                  } else if (own) {
                    setState(() => _selectedBackgammonPoint = point);
                  }
                },
                child: Container(
                  decoration: BoxDecoration(color: selected ? PatoghTheme.orange.withAlpha(70) : const Color(0xFF604531), borderRadius: BorderRadius.circular(8), border: Border.all(color: selected ? PatoghTheme.orange : Colors.white12, width: selected ? 2 : 1)),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('$point', style: const TextStyle(color: Colors.white70, fontSize: 9)),
                      if (chips > 0) Flexible(child: FittedBox(child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (var n=0; n<chips.clamp(0,5); n++) Container(margin: const EdgeInsets.symmetric(vertical: 1), width: 20, height: 12, decoration: BoxDecoration(color: count > 0 ? colors[0] : colors[1], borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white70, width: 0.6))),
                        if (chips > 5) Text('+${chips - 5}', style: const TextStyle(color: Colors.white, fontSize: 8)),
                      ]))),
                      const SizedBox(height: 2),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: enabled && myBar>0 ? () => setState(() => _selectedBackgammonPoint = 0) : null, child: Text('بار من: $myBar'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.icon(onPressed: enabled && !rolled ? () => _action({'type':'roll'}) : null, icon: const Icon(Icons.casino_rounded), label: const Text('تاس بریز'))),
        ]),
        if (_selectedBackgammonPoint != null) ...[
          const SizedBox(height: 8),
          Text(_selectedBackgammonPoint == 0 ? 'مبدأ انتخاب‌شده: بار' : 'مبدأ انتخاب‌شده: خانه ${_selectedBackgammonPoint}', style: const TextStyle(color: PatoghTheme.teal, fontSize: 10)),
          const SizedBox(height: 5),
          Wrap(spacing: 8, children: [
            for (final die in dice)
              ActionChip(label: Text('$die'), onPressed: enabled ? () => _action({'type':'move','from':_selectedBackgammonPoint,'die':die}) : null),
          ]),
        ] else if (rolled && dice.isNotEmpty)
          Text(myBar > 0 ? 'مهره روی بار داری؛ ابتدا از خانه ورودی تاس، مهره را وارد کن.' : 'ابتدا نقطه‌ای را که مهره خودت روی آن است انتخاب کن.', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.5)),
        const SizedBox(height: 6),
        Text(enabled ? 'تاس از سرور تولید می‌شود؛ زدن مهره، ورود از بار، زدن مهره حریف و بیرون‌بردن در سرور اعتبارسنجی می‌شود.' : 'پس از نوبت حریف، تاس و وضعیت صفحه به‌روزرسانی می‌شود.', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.5)),
      ],
    );
  }

  Widget _message(String text, {bool error = false}) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: PatoghTheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: error ? const Color(0xFFEABBCB).withAlpha(130) : PatoghTheme.surface2,
      ),
    ),
    child: Text(text, style: const TextStyle(fontSize: 12, height: 1.65)),
  );
}
