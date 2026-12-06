import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/training.dart';
import '../services/api_service.dart';
import '../services/local_db.dart' show LocalDb, dayKey;
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/score_dialog.dart';

/// Personal Records in two categories: Benchmark WODs and Barbell PRs.
/// Records are stored on the server, so they match the website and survive a new phone.
class PersonalRecordsScreen extends StatefulWidget {
  final int userId;
  const PersonalRecordsScreen({super.key, required this.userId});

  @override
  State<PersonalRecordsScreen> createState() => _PersonalRecordsScreenState();
}

class _PersonalRecordsScreenState extends State<PersonalRecordsScreen> {
  List<Map> _movements = [];
  List<Map> _records = [];
  bool _loading = true;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _apply(Map<String, dynamic>? data) {
    if (data == null) return;
    _movements = (data['movements'] as List? ?? const []).whereType<Map>().toList();
    _records = (data['records'] as List? ?? const []).whereType<Map>().toList();
  }

  Future<void> _load() async {
    var data = await ApiService.getPersonalRecords();
    if (data != null && !ApiService.lastResultFromCache && await _uploadPhoneRecords(data)) {
      data = await ApiService.getPersonalRecords() ?? data;
    }
    if (!mounted) return;
    setState(() {
      _apply(data);
      _offline = ApiService.lastResultFromCache;
      _error = data == null ? ApiService.lastError : null;
      _loading = false;
    });
  }

  /// One time per member: copy barbell PRs that older app versions kept only on this phone
  /// to the server, so they appear here and on the website. Returns true if anything was sent.
  Future<bool> _uploadPhoneRecords(Map<String, dynamic> server) async {
    final flag = 'phone_prs_uploaded_${widget.userId}';
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(flag) ?? false) return false;
    try {
      final local = await LocalDb.allRecords(widget.userId);
      final byName = {
        for (final m in (server['movements'] as List? ?? const []).whereType<Map>())
          if (m['score_type'] == 'weight') '${m['name']}'.toLowerCase(): int.tryParse('${m['id']}') ?? 0,
      };
      final existing = {
        for (final r in (server['records'] as List? ?? const []).whereType<Map>()) '${r['movement_name']}|${r['recorded_date']}'.toLowerCase(),
      };
      var sent = false;
      for (final r in local) {
        final id = byName[r.movement.trim().toLowerCase()];
        if (id == null || existing.contains('${r.movement.trim()}|${r.day}'.toLowerCase())) continue;
        final kg = r.unit.toLowerCase().startsWith('lb') ? (r.value * 0.45359237 * 2).round() / 2 : r.value;
        if (await ApiService.savePersonalRecord(movementId: id, value: kg.toStringAsFixed(kg % 1 == 0 ? 0 : 1), date: r.day) == null &&
            ApiService.lastFailureWasNetwork) {
          return sent; // try again next time
        }
        sent = true;
      }
      await prefs.setBool(flag, true);
      return sent;
    } catch (_) {
      return false;
    }
  }

  Future<void> _add(Map m) async {
    final type = ScoreType.parse(m['score_type']);
    final entry = await showScoreDialog(
      context,
      title: '${m['name']}',
      type: type,
      description: '${m['description'] ?? ''}',
      askNotes: false,
      askDate: true,
      saveLabel: 'Add Record',
    );
    if (entry == null) return;
    final data = await ApiService.savePersonalRecord(movementId: int.tryParse('${m['id']}') ?? 0, value: entry.score, date: dayKey(entry.date));
    if (!mounted) return;
    if (data == null) {
      showMessage(context, ApiService.lastError, error: true);
      return;
    }
    final before = m['best'] is Map ? '${(m['best'] as Map)['id']}' : null;
    setState(() => _apply(data));
    final now = _movements.where((x) => '${x['id']}' == '${m['id']}').firstOrNull;
    final isPr = now?['best'] is Map && '${(now!['best'] as Map)['id']}' != before;
    showMessage(context, isPr ? 'New PR! 🎉 ${now['name']}: ${(now['best'] as Map)['value']}' : 'Record saved. 💪');
  }

  Future<void> _delete(Map r) async {
    final data = await ApiService.deletePersonalRecord(int.tryParse('${r['id']}') ?? 0);
    if (!mounted) return;
    if (data == null) {
      showMessage(context, ApiService.lastError, error: true);
      return;
    }
    setState(() => _apply(data));
  }

  void _openMovement(Map m) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        final current = _movements.where((x) => '${x['id']}' == '${m['id']}').firstOrNull ?? m;
        final history = _records.where((r) => '${r['movement_id']}' == '${m['id']}').toList();
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.92,
          builder: (ctx, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(20), children: [
            Row(children: [
              Expanded(child: Text('${current['name']}', style: const TextStyle(color: AppColors.brand, fontSize: 22, fontWeight: FontWeight.bold))),
              Text(ScoreType.parse(current['score_type']).label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ]),
            if ('${current['description'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('${current['description']}', style: const TextStyle(color: Colors.white70, height: 1.4)),
            ],
            const SizedBox(height: 16),
            ElevatedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add Record'),
              onPressed: () async {
                await _add(current);
                setSheet(() {});
              },
            ),
            const SizedBox(height: 16),
            const SectionTitle('History'),
            if (history.isEmpty) const InfoCard('No records yet. Add your first one!'),
            for (final r in history)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: cardDecoration(borderOpacity: r['is_best'] == true ? 0.7 : 0.15),
                child: ListTile(
                  leading: Icon(r['is_best'] == true ? Icons.emoji_events : Icons.history, color: r['is_best'] == true ? AppColors.streak : Colors.white38),
                  title: Text('${r['record_value']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  subtitle: Text(_date(r['recorded_date']), style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.white38),
                    tooltip: 'Delete',
                    onPressed: () async {
                      await _delete(r);
                      setSheet(() {});
                    },
                  ),
                ),
              ),
          ]),
        );
      }),
    );
  }

  static String _date(dynamic raw) {
    final d = DateTime.tryParse('${raw ?? ''}');
    return d == null ? '' : DateFormat('d MMM yyyy').format(d);
  }

  Widget _list(String category) {
    final list = _movements.where((m) => m['category'] == category).toList();
    final logged = list.where((m) => m['best'] is Map).length;
    return RefreshIndicator(
      color: AppColors.brand,
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_offline) const OfflineBanner(),
        if (_loading)
          const Loading()
        else if (list.isEmpty)
          InfoCard(_error ?? 'No movements yet.', icon: _error == null ? Icons.info_outline : Icons.error_outline)
        else ...[
          Text('$logged of ${list.length} logged — tap a movement to add a record or see its history.',
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 12),
          for (final m in list) _movementTile(m),
        ],
      ]),
    );
  }

  Widget _movementTile(Map m) {
    final best = m['best'] is Map ? m['best'] as Map : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: cardDecoration(borderOpacity: best == null ? 0.12 : 0.4),
      child: ListTile(
        onTap: () => _openMovement(m),
        title: Text('${m['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        subtitle: '${m['description'] ?? ''}'.isEmpty
            ? null
            : Text('${m['description']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)),
        trailing: best == null
            ? const Icon(Icons.add_circle_outline, color: Colors.white38)
            : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${best['value']}', style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold, fontSize: 15)),
                Text(_date(best['date']), style: const TextStyle(color: Colors.white38, fontSize: 11)),
              ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Personal Records'),
            bottom: const TabBar(
              indicatorColor: AppColors.brand,
              labelColor: AppColors.brand,
              unselectedLabelColor: Colors.white60,
              tabs: [Tab(text: 'Benchmark WODs'), Tab(text: 'Barbell PRs')],
            ),
          ),
          body: TabBarView(children: [_list('benchmark'), _list('barbell')]),
        ),
      );
}
