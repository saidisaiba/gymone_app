import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/training.dart';
import '../services/api_service.dart';
import '../services/local_db.dart' show dayKey;
import '../theme.dart';
import '../widgets/common.dart';

/// Coaches and admins: post the WOD (normally the night before) and see what is programmed.
class PostWodScreen extends StatefulWidget {
  const PostWodScreen({super.key});

  @override
  State<PostWodScreen> createState() => _PostWodScreenState();
}

class _PostWodScreenState extends State<PostWodScreen> {
  List<dynamic> _wods = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final wods = await ApiService.getWods();
    if (!mounted) return;
    setState(() {
      _wods = wods..sort((a, b) => '${(b as Map)['wod_date']}'.compareTo('${(a as Map)['wod_date']}'));
      _loading = false;
    });
  }

  Future<void> _edit([Map? wod]) async {
    // New WOD: today if today has none yet, otherwise tomorrow (posted the night before).
    final now = DateTime.now();
    final todayPosted = _wods.any((w) => '${(w as Map)['wod_date']}' == dayKey(now));
    final suggested = todayPosted ? now.add(const Duration(days: 1)) : now;
    var date = DateTime.tryParse('${wod?['wod_date'] ?? ''}') ?? DateTime(suggested.year, suggested.month, suggested.day);
    var type = ScoreType.parse(wod?['score_type'] ?? 'time');
    final titleC = TextEditingController(text: '${wod?['title'] ?? ''}');
    final detailsC = TextEditingController(text: '${wod?['details'] ?? ''}');
    String? error;
    var saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(wod == null ? 'Post WOD' : 'Edit WOD', style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(switch (dayKey(date)) {
                  final d when d == dayKey(DateTime.now()) => 'Today • ${DateFormat('EEE d MMM').format(date)}',
                  final d when d == dayKey(DateTime.now().add(const Duration(days: 1))) => 'Tomorrow • ${DateFormat('EEE d MMM').format(date)}',
                  _ => DateFormat('EEEE d MMM yyyy').format(date),
                }),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: DateTime.now().subtract(const Duration(days: 30)),
                    lastDate: DateTime.now().add(const Duration(days: 120)),
                  );
                  if (picked != null) setState(() => date = picked);
                },
              ),
              const SizedBox(height: 12),
              TextField(controller: titleC, maxLength: 150, decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Fran, Hero WOD')),
              DropdownButtonFormField<ScoreType>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Scored By'),
                items: [for (final t in ScoreType.values) DropdownMenuItem(value: t, child: Text(t.label))],
                onChanged: (v) => setState(() => type = v ?? type),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: detailsC,
                minLines: 6,
                maxLines: 14,
                decoration: const InputDecoration(labelText: 'Workout', hintText: 'Warm-up, strength, metcon…', alignLabelWithHint: true),
              ),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: AppColors.danger))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (titleC.text.trim().isEmpty || detailsC.text.trim().isEmpty) {
                        setState(() => error = 'Enter a title and the workout.');
                        return;
                      }
                      setState(() => saving = true);
                      final ok = await ApiService.saveWod(date: dayKey(date), title: titleC.text.trim(), details: detailsC.text.trim(), scoreType: type.key);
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
              child: const Text('Post WOD'),
            ),
          ],
        ),
      ),
    );
    _load();
  }

  Future<void> _delete(Map wod) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete WOD?'),
        content: Text('"${wod['title']}" and its results will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true) return;
    if (!await ApiService.deleteWod(int.tryParse('${wod['id']}') ?? 0) && mounted) showMessage(context, ApiService.lastError, error: true);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final today = dayKey(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Post WOD')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _edit, icon: const Icon(Icons.add), label: const Text('Post WOD')),
      body: RefreshIndicator(
        color: AppColors.brand,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
          children: [
            const InfoCard('Post the WOD the night before — members see tomorrow\'s WOD as soon as it is posted. One WOD per day; posting on a date that has one replaces it.'),
            const SizedBox(height: 16),
            const SectionTitle('Programmed WODs'),
            if (_loading)
              const Loading()
            else if (_wods.isEmpty)
              InfoCard(ApiService.lastError.isNotEmpty ? ApiService.lastError : 'Nothing programmed yet.')
            else
              for (final w in _wods.whereType<Map>())
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: cardDecoration(borderOpacity: '${w['wod_date']}' == today ? 0.8 : 0.2),
                  child: ListTile(
                    title: Text('${w['title']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '${formatDayHeader(DateTime.tryParse('${w['wod_date']}') ?? DateTime.now())} • ${w['result_count'] ?? 0} results',
                      style: const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    onTap: () => _edit(w),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline, color: Colors.white38), onPressed: () => _delete(w)),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
