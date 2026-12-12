import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/training.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/local_db.dart' show dayKey;
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/score_dialog.dart';
import 'post_wod_screen.dart';
import 'wod_timer_screen.dart';

/// Today's WOD (and tomorrow's once the coach has posted it the night before),
/// with History, the daily Results sheet, Log Result and the Timer.
class WodScreen extends StatefulWidget {
  final UserModel user;
  final bool showTomorrow;
  const WodScreen({super.key, required this.user, this.showTomorrow = false});

  @override
  State<WodScreen> createState() => _WodScreenState();
}

class _WodScreenState extends State<WodScreen> {
  /// Coaches can program a week ahead: today + the next 6 days.
  static const _daysShown = 7;

  Map<String, Map<String, dynamic>> _week = {};
  late String _selected = dayKey(DateTime.now().add(Duration(days: widget.showTomorrow ? 1 : 0)));
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final week = await ApiService.getWeekWods();
    if (!mounted) return;
    setState(() {
      _week = week;
      _loading = false;
    });
  }

  List<DateTime> get _days {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return [for (var i = 0; i < _daysShown; i++) today.add(Duration(days: i))];
  }

  String _dayLabel(DateTime d, int index) => switch (index) {
        0 => 'Today',
        1 => 'Tomorrow',
        _ => DateFormat('EEE d').format(d),
      };

  bool get _isStaff => widget.user.isCoach || widget.user.isAdmin;

  void _push(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)).then((_) => _load());

  @override
  Widget build(BuildContext context) {
    final wod = _week[_selected];
    final isToday = _selected == dayKey(DateTime.now());
    final selectedDate = DateTime.tryParse(_selected) ?? DateTime.now();
    final canLog = wod != null && '${wod['wod_date'] ?? ''}'.compareTo(dayKey(DateTime.now())) <= 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text("Today's WOD"),
        actions: [
          IconButton(icon: const Icon(Icons.timer_outlined), tooltip: 'Timer', onPressed: () => _push(const WodTimerScreen())),
          if (_isStaff) IconButton(icon: const Icon(Icons.edit_calendar), tooltip: 'Post WOD', onPressed: () => _push(const PostWodScreen())),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.brand,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final (i, d) in _days.indexed)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey('wod_day_${dayKey(d)}'),
                        label: Text(_week.containsKey(dayKey(d)) ? '${_dayLabel(d, i)} •' : _dayLabel(d, i)),
                        selected: _selected == dayKey(d),
                        onSelected: (_) => setState(() => _selected = dayKey(d)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Loading()
            else if (wod == null)
              InfoCard(isToday
                  ? "Today's WOD hasn't been posted yet. Check back later or ask your coach."
                  : "The WOD for ${DateFormat('EEEE d MMMM').format(selectedDate)} hasn't been posted yet. Check back later.")
            else
              WodDetailsCard(wod: wod),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: _BigButton(icon: Icons.history, label: 'History', onTap: () => _push(const ResultHistoryScreen()))),
              const SizedBox(width: 12),
              Expanded(
                child: _BigButton(
                  icon: Icons.emoji_events_outlined,
                  label: 'Results',
                  badge: int.tryParse('${wod?['result_count'] ?? ''}') ?? 0,
                  onTap: wod == null ? null : () => _push(ResultsScreen(wod: wod)),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: wod == null
                    ? null
                    : canLog
                        ? () => _push(ResultsScreen(wod: wod, openLogDialog: true))
                        : () => showMessage(
                            context, 'This WOD is for ${DateFormat('EEEE d MMMM').format(selectedDate)}. You can log your result on that day.',
                            error: true),
                child: Text(wod != null && !canLog ? 'Log Result (On The Day)' : 'Log Result', style: const TextStyle(fontSize: 16, letterSpacing: 0.5)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final int badge;
  final VoidCallback? onTap;
  const _BigButton({required this.icon, required this.label, this.badge = 0, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? Colors.white30 : Colors.white;
    return Stack(clipBehavior: Clip.none, children: [
      InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 82,
          width: double.infinity,
          decoration: cardDecoration(borderOpacity: 0.3),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: onTap == null ? Colors.white30 : AppColors.brand, size: 26),
            const SizedBox(height: 6),
            Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
          ]),
        ),
      ),
      if (badge > 0)
        Positioned(
          top: -8,
          right: -6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: AppColors.brandStrong, borderRadius: BorderRadius.circular(12)),
            child: Text('$badge', style: const TextStyle(color: AppColors.onBrand, fontWeight: FontWeight.bold, fontSize: 12)),
          ),
        ),
    ]);
  }
}

class WodDetailsCard extends StatelessWidget {
  final Map<String, dynamic> wod;
  const WodDetailsCard({super.key, required this.wod});

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse('${wod['wod_date'] ?? ''}');
    final coach = '${wod['coach_name'] ?? ''}';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: cardDecoration(borderOpacity: 0.5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${wod['title'] ?? 'WOD'}', style: const TextStyle(color: AppColors.brand, fontSize: 20, fontWeight: FontWeight.bold)),
          ),
          _Chip(ScoreType.parse(wod['score_type']).label),
        ]),
        if (date != null) ...[
          const SizedBox(height: 4),
          Text(DateFormat('EEEE d MMMM').format(date), style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ],
        const SizedBox(height: 14),
        SelectableText('${wod['details'] ?? ''}', style: const TextStyle(color: Colors.white, height: 1.6, fontSize: 15)),
        if (coach.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Posted by $coach', style: const TextStyle(color: Colors.white38, fontSize: 12)),
        ],
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  final String text;
  const _Chip(this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: AppColors.brand.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: const TextStyle(color: AppColors.brand, fontSize: 11, fontWeight: FontWeight.bold)),
      );
}

/// The daily Results sheet: grouped by division (Rx - Men, Rx - Women, Scaled - …),
/// ranked inside each division, with fist bumps.
class ResultsScreen extends StatefulWidget {
  final Map<String, dynamic> wod;
  final bool openLogDialog;
  const ResultsScreen({super.key, required this.wod, this.openLogDialog = false});

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  List<Map> _results = [];
  String? _myGender;
  bool _loading = true;
  bool _offline = false;
  String? _error;

  int get _wodId => int.tryParse('${widget.wod['id']}') ?? 0;
  ScoreType get _type => ScoreType.parse(widget.wod['score_type']);
  bool get _canLog => '${widget.wod['wod_date'] ?? ''}'.compareTo(dayKey(DateTime.now())) <= 0;

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.openLogDialog && mounted && _canLog) _logResult();
    });
  }

  Future<void> _load() async {
    final data = await ApiService.getWodResults(_wodId);
    if (!mounted) return;
    setState(() {
      if (data != null) {
        _results = (data['results'] as List? ?? const []).whereType<Map>().toList();
        _myGender = data['my_gender'] as String?;
      }
      _offline = ApiService.lastResultFromCache;
      _error = data == null ? ApiService.lastError : null;
      _loading = false;
    });
  }

  Map? get _mine => _results.where((r) => r['is_mine'] == true).firstOrNull;

  Future<void> _logResult() async {
    final mine = _mine;
    final entry = await showScoreDialog(
      context,
      title: mine == null ? 'Log Result' : 'Update My Result',
      type: _type,
      description: '${widget.wod['title'] ?? ''}',
      initialScore: '${mine?['score'] ?? ''}',
      initialRx: mine?['rx'] != false,
      initialNotes: '${mine?['notes'] ?? ''}',
      askRx: true,
      askGender: true,
      initialGender: mine?['gender'] as String? ?? _myGender,
    );
    if (entry == null) return;
    final results = await ApiService.saveWodResult(wodId: _wodId, score: entry.score, rx: entry.rx, notes: entry.notes, gender: entry.gender);
    if (!mounted) return;
    if (results == null) {
      showMessage(context, ApiService.lastError, error: true);
      return;
    }
    showMessage(context, 'Result saved. Great work! 💪');
    setState(() {
      _results = results.whereType<Map>().toList();
      _myGender = entry.gender ?? _myGender;
    });
  }

  void _explainNotYet() {
    final date = DateTime.tryParse('${widget.wod['wod_date'] ?? ''}');
    final day = date == null ? 'the day of the WOD' : DateFormat('EEEE d MMMM').format(date);
    showMessage(context, 'This WOD is for $day. You can log your result from that day.', error: true);
  }

  Future<void> _bump(Map r) async {
    final id = int.tryParse('${r['id']}') ?? 0;
    // Show it straight away, then confirm with the server.
    final was = r['bumped'] == true;
    final count = int.tryParse('${r['bumps']}') ?? 0;
    setState(() {
      r['bumped'] = !was;
      r['bumps'] = count + (was ? -1 : 1);
    });
    final res = await ApiService.toggleBump(id);
    if (!mounted) return;
    setState(() {
      r['bumped'] = res?.bumped ?? was;
      r['bumps'] = res?.bumps ?? count;
    });
    if (res == null) showMessage(context, ApiService.lastError, error: true);
  }

  Future<void> _delete(Map r) async {
    final ok = await ApiService.deleteWodResult(int.tryParse('${r['id']}') ?? 0);
    if (!mounted) return;
    if (!ok) showMessage(context, ApiService.lastError, error: true);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final mine = _mine;
    final children = <Widget>[];
    String? division;
    for (final r in _results) {
      if (r['division'] != division) {
        division = '${r['division'] ?? ''}';
        children.add(Container(
          width: double.infinity,
          color: Colors.white.withValues(alpha: 0.05),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(division.toUpperCase(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 12, fontWeight: FontWeight.w600)),
        ));
      }
      children.add(_ResultRow(r, onBump: () => _bump(r), onDelete: r['is_mine'] == true ? () => _delete(r) : null));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Results')),
      // Always visible: for a WOD dated later, tapping explains when results open.
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('log_result'),
        onPressed: _canLog ? _logResult : _explainNotYet,
        backgroundColor: _canLog ? null : AppColors.surfaceHigh,
        icon: Icon(mine == null ? Icons.add : Icons.edit),
        label: Text(mine == null ? 'Log Result' : 'Update My Result'),
      ),
      body: RefreshIndicator(
        color: AppColors.brand,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
          children: [
            if (_offline) const OfflineBanner(),
            Container(
              decoration: cardDecoration(borderOpacity: 0.2),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Column(children: [
                    Text('${widget.wod['title'] ?? 'WOD'}'.toUpperCase(),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text('${_results.length} Result${_results.length == 1 ? '' : 's'} • ${_type.label}',
                        style: const TextStyle(color: Colors.white60, fontSize: 13)),
                  ]),
                ),
                if (_loading)
                  const Loading()
                else if (_error != null && _results.isEmpty)
                  Padding(padding: const EdgeInsets.all(12), child: InfoCard(_error!, icon: Icons.error_outline))
                else if (_results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: InfoCard(_canLog ? 'No results yet — tap Log Result to be the first on the board!' : 'This WOD is for a later day. Results open on the day of the WOD.',
                        icon: Icons.emoji_events_outlined),
                  )
                else
                  ...children,
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  final Map r;
  final VoidCallback onBump;
  final VoidCallback? onDelete;
  const _ResultRow(this.r, {required this.onBump, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final mine = r['is_mine'] == true;
    final bumped = r['bumped'] == true;
    final name = '${r['name'] ?? ''}';
    final avatar = '${r['avatar'] ?? ''}';
    final notes = '${r['notes'] ?? ''}';
    return InkWell(
      onLongPress: onDelete == null
          ? null
          : () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Delete My Result?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: AppColors.danger))),
                  ],
                ),
              );
              if (ok == true) onDelete!();
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: mine ? AppColors.brand.withValues(alpha: 0.07) : null,
          border: const Border(bottom: BorderSide(color: Colors.white10)),
        ),
        child: Row(children: [
          SizedBox(width: 22, child: Text('${r['rank'] ?? ''}', style: const TextStyle(color: Colors.white38, fontSize: 12, fontWeight: FontWeight.bold))),
          CircleAvatar(
            radius: 20,
            backgroundColor: AppColors.surfaceHigh,
            foregroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
            child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, overflow: TextOverflow.ellipsis, style: TextStyle(color: mine ? AppColors.brand : Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
              if (notes.isNotEmpty) Text(notes, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ]),
          ),
          const SizedBox(width: 8),
          Material(
            color: bumped ? AppColors.brandStrong : Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: BorderSide(color: bumped ? AppColors.brandStrong : Colors.white24)),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: onBump,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Text('👊 ${r['bumps'] ?? 0}',
                    style: TextStyle(color: bumped ? AppColors.onBrand : Colors.white70, fontWeight: FontWeight.w600, fontSize: 13)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48),
            child: Text('${r['score'] ?? ''}', textAlign: TextAlign.right, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ]),
      ),
    );
  }
}

/// History: my own logged results, newest first.
class ResultHistoryScreen extends StatefulWidget {
  const ResultHistoryScreen({super.key});

  @override
  State<ResultHistoryScreen> createState() => _ResultHistoryScreenState();
}

class _ResultHistoryScreenState extends State<ResultHistoryScreen> {
  List<dynamic> _items = [];
  bool _loading = true;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await ApiService.getMyResults();
    if (!mounted) return;
    setState(() {
      _items = items;
      _offline = ApiService.lastResultFromCache;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final error = ApiService.lastError;
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: RefreshIndicator(
        color: AppColors.brand,
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_offline) const OfflineBanner(),
          if (_loading)
            const Loading()
          else if (_items.isEmpty)
            InfoCard(error.isNotEmpty && !_offline ? error : 'Your logged results will appear here.', icon: Icons.history)
          else
            for (final h in _items.whereType<Map>())
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: cardDecoration(borderOpacity: 0.2),
                child: ListTile(
                  title: Text('${h['title']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    '${_date(h['wod_date'])}${'${h['notes'] ?? ''}'.isEmpty ? '' : ' • ${h['notes']}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('${h['score']}', style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold, fontSize: 15)),
                    Text('${h['rx'] == false ? 'Scaled' : 'Rx'} • 👊 ${h['bumps'] ?? 0}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  ]),
                ),
              ),
        ]),
      ),
    );
  }

  static String _date(dynamic raw) {
    final d = DateTime.tryParse('${raw ?? ''}');
    return d == null ? '' : DateFormat('EEE d MMM yyyy').format(d);
  }
}
