import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/training.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/local_db.dart' show dayKey;
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/score_dialog.dart';

String _range(Map c) {
  final s = DateTime.tryParse('${c['start_date']}');
  final e = DateTime.tryParse('${c['end_date']}');
  if (s == null || e == null) return '';
  return '${DateFormat('d MMM').format(s)} – ${DateFormat('d MMM yyyy').format(e)}';
}

Widget _statusChip(String status) {
  final (label, color) = switch (status) {
    'active' => ('Active', AppColors.brand),
    'upcoming' => ('Upcoming', AppColors.water),
    _ => ('Ended', Colors.white38),
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
    child: Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
  );
}

/// Box Challenge: challenges everyone can join, with a leaderboard.
class ChallengesScreen extends StatefulWidget {
  final UserModel user;
  const ChallengesScreen({super.key, required this.user});

  @override
  State<ChallengesScreen> createState() => _ChallengesScreenState();
}

class _ChallengesScreenState extends State<ChallengesScreen> {
  List<dynamic> _challenges = [];
  bool _loading = true;
  bool _offline = false;

  bool get _isStaff => widget.user.isCoach || widget.user.isAdmin;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await ApiService.getChallenges();
    if (!mounted) return;
    setState(() {
      _challenges = list;
      _offline = ApiService.lastResultFromCache;
      _loading = false;
    });
  }

  void _open(Map c) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ChallengeDetailScreen(challengeId: int.tryParse('${c['id']}') ?? 0, isStaff: _isStaff, preview: c)),
      ).then((_) => _load());

  @override
  Widget build(BuildContext context) {
    final error = ApiService.lastError;
    return Scaffold(
      appBar: AppBar(title: const Text('Box Challenge')),
      floatingActionButton: _isStaff
          ? FloatingActionButton.extended(
              onPressed: () => showChallengeEditor(context).then((_) => _load()),
              icon: const Icon(Icons.add),
              label: const Text('New Challenge'),
            )
          : null,
      body: RefreshIndicator(
        color: AppColors.brand,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
          children: [
            if (_offline) const OfflineBanner(),
            if (_loading)
              const Loading()
            else if (_challenges.isEmpty)
              InfoCard(error.isNotEmpty && !_offline ? error : 'No challenges right now. Stay tuned!', icon: Icons.emoji_events_outlined)
            else
              for (final c in _challenges.whereType<Map>())
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: cardDecoration(borderOpacity: c['status'] == 'active' ? 0.5 : 0.15),
                  child: ListTile(
                    onTap: () => _open(c),
                    leading: const Icon(Icons.emoji_events, color: AppColors.streak),
                    title: Text('${c['title']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '${_range(c)} • ${c['entry_count'] ?? 0} joined${c['my_score'] != null ? ' • Me: ${c['my_score']}' : ''}',
                      style: const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    trailing: _statusChip('${c['status']}'),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class ChallengeDetailScreen extends StatefulWidget {
  final int challengeId;
  final bool isStaff;
  final Map? preview;
  const ChallengeDetailScreen({super.key, required this.challengeId, this.isStaff = false, this.preview});

  @override
  State<ChallengeDetailScreen> createState() => _ChallengeDetailScreenState();
}

class _ChallengeDetailScreenState extends State<ChallengeDetailScreen> {
  Map<String, dynamic>? _c;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await ApiService.getChallenge(widget.challengeId);
    if (!mounted) return;
    setState(() {
      _c = c;
      _loading = false;
    });
  }

  Map? get _mine => (_c?['entries'] as List? ?? const []).whereType<Map>().where((e) => e['is_mine'] == true).firstOrNull;

  Future<void> _submit() async {
    final c = _c;
    if (c == null) return;
    final mine = _mine;
    final entry = await showScoreDialog(
      context,
      title: mine == null ? 'Join Challenge' : 'Update My Score',
      type: ScoreType.parse(c['score_type']),
      description: '${c['title']}',
      initialScore: '${mine?['score'] ?? ''}',
      initialNotes: '${mine?['notes'] ?? ''}',
      saveLabel: mine == null ? 'Join' : 'Save',
    );
    if (entry == null) return;
    final updated = await ApiService.saveChallengeEntry(challengeId: widget.challengeId, score: entry.score, notes: entry.notes);
    if (!mounted) return;
    if (updated == null) {
      showMessage(context, ApiService.lastError, error: true);
      return;
    }
    showMessage(context, "You're on the leaderboard! 🔥");
    setState(() => _c = updated);
  }

  Future<void> _leave() async {
    if (!await ApiService.deleteChallengeEntry(widget.challengeId) && mounted) showMessage(context, ApiService.lastError, error: true);
    _load();
  }

  Future<void> _deleteChallenge() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Challenge?'),
        content: const Text('The challenge and its leaderboard will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true) return;
    if (await ApiService.deleteChallenge(widget.challengeId)) {
      if (mounted) Navigator.pop(context);
    } else if (mounted) {
      showMessage(context, ApiService.lastError, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c ?? widget.preview;
    final active = c?['status'] == 'active';
    final mine = _mine;
    final entries = (_c?['entries'] as List? ?? const []).whereType<Map>().toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Box Challenge'),
        actions: [
          if (widget.isStaff && _c != null) ...[
            IconButton(icon: const Icon(Icons.edit), tooltip: 'Edit', onPressed: () => showChallengeEditor(context, existing: _c).then((_) => _load())),
            IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _deleteChallenge),
          ],
        ],
      ),
      floatingActionButton: active && _c != null
          ? FloatingActionButton.extended(
              onPressed: _submit,
              icon: Icon(mine == null ? Icons.flag : Icons.edit),
              label: Text(mine == null ? 'Join Challenge' : 'Update My Score'),
            )
          : null,
      body: c == null
          ? (_loading ? const Loading() : Padding(padding: const EdgeInsets.all(16), child: InfoCard(ApiService.lastError)))
          : RefreshIndicator(
              color: AppColors.brand,
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
                Row(children: [
                  Expanded(child: Text('${c['title']}', style: const TextStyle(color: AppColors.brand, fontSize: 20, fontWeight: FontWeight.bold))),
                  _statusChip('${c['status']}'),
                ]),
                const SizedBox(height: 4),
                Text('${_range(c)} • Scored by ${ScoreType.parse(c['score_type']).label}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: cardDecoration(borderOpacity: 0.2),
                  child: SelectableText('${c['description'] ?? ''}', style: const TextStyle(color: Colors.white, height: 1.5)),
                ),
                const SizedBox(height: 20),
                SectionTitle('Leaderboard', trailing: Text('${entries.length} Joined', style: const TextStyle(color: Colors.white54))),
                if (_loading)
                  const Loading()
                else if (entries.isEmpty)
                  const InfoCard('Nobody has joined yet — be the first!', icon: Icons.flag_outlined)
                else
                  for (final e in entries) LeaderboardTile(e, onDelete: e['is_mine'] == true ? _leave : null),
              ]),
            ),
    );
  }
}

/// Coaches/admins: create or edit a challenge.
Future<void> showChallengeEditor(BuildContext context, {Map? existing}) async {
  final titleC = TextEditingController(text: '${existing?['title'] ?? ''}');
  final descC = TextEditingController(text: '${existing?['description'] ?? ''}');
  var type = ScoreType.parse(existing?['score_type'] ?? 'reps');
  var start = DateTime.tryParse('${existing?['start_date'] ?? ''}') ?? DateTime.now();
  var end = DateTime.tryParse('${existing?['end_date'] ?? ''}') ?? DateTime.now().add(const Duration(days: 30));
  String? error;
  var saving = false;

  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        Future<void> pick(bool isStart) async {
          final picked = await showDatePicker(
            context: ctx,
            initialDate: isStart ? start : end,
            firstDate: DateTime.now().subtract(const Duration(days: 365)),
            lastDate: DateTime.now().add(const Duration(days: 365)),
          );
          if (picked != null) setState(() => isStart ? start = picked : end = picked);
        }

        return AlertDialog(
          title: Text(existing == null ? 'New Challenge' : 'Edit Challenge', style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: titleC, maxLength: 150, decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. December Burpee Challenge')),
              TextField(
                controller: descC,
                minLines: 4,
                maxLines: 10,
                decoration: const InputDecoration(labelText: 'Rules', hintText: 'Standards, how to score…', alignLabelWithHint: true),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ScoreType>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Scored By'),
                items: [for (final t in ScoreType.values) DropdownMenuItem(value: t, child: Text(t.label))],
                onChanged: (v) => setState(() => type = v ?? type),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => pick(true), child: Text('Start ${DateFormat('d MMM').format(start)}'))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () => pick(false), child: Text('End ${DateFormat('d MMM').format(end)}'))),
              ]),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: AppColors.danger))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (titleC.text.trim().isEmpty || descC.text.trim().isEmpty) {
                        setState(() => error = 'Enter a title and the rules.');
                        return;
                      }
                      if (end.isBefore(start)) {
                        setState(() => error = 'The end date must be on or after the start date.');
                        return;
                      }
                      setState(() => saving = true);
                      final ok = await ApiService.saveChallenge(
                        id: int.tryParse('${existing?['id'] ?? ''}'),
                        title: titleC.text.trim(),
                        description: descC.text.trim(),
                        scoreType: type.key,
                        startDate: dayKey(start),
                        endDate: dayKey(end),
                      );
                      if (!ctx.mounted) return;
                      if (ok) {
                        Navigator.pop(ctx);
                      } else {
                        setState(() {
                          saving = false;
                          error = ApiService.lastError;
                        });
                      }
                    },
              child: const Text('Save Challenge'),
            ),
          ],
        );
      },
    ),
  );
}
