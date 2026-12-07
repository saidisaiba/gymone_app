import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/training.dart';
import '../theme.dart';

typedef ScoreEntry = ({String score, bool rx, String notes, DateTime date, String? gender});

/// Asks for a score in the right format. [askRx] adds the Rx / Scaled choice (WOD results),
/// [askDate] adds a date (personal records), [askNotes] adds a notes field.
Future<ScoreEntry?> showScoreDialog(
  BuildContext context, {
  required String title,
  required ScoreType type,
  String? description,
  String initialScore = '',
  bool initialRx = true,
  String initialNotes = '',
  bool askRx = false,
  bool askNotes = true,
  bool askDate = false,
  bool askGender = false,
  String? initialGender,
  String saveLabel = 'Save',
}) {
  // Phone number pads have no ":" or "+" key, so time and rounds + reps get one number
  // box per part, joined into "4:35" / "12+5" for the server.
  final split = ScoreParts.split(type, initialScore);
  final scoreC = TextEditingController(text: split.length == 1 ? split[0] : '');
  final partCs = [for (final p in split.length > 1 ? split : const <String>[]) TextEditingController(text: p)];
  if (partCs.isEmpty && type.usesParts) {
    partCs.addAll(List.generate(ScoreParts.labels(type).length, (_) => TextEditingController()));
  }
  final notesC = TextEditingController(text: initialNotes);
  var rx = initialRx;
  var gender = initialGender;
  var date = DateTime.now();
  String? error;

  return showDialog<ScoreEntry>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        void submit() {
          final s = type.usesParts ? ScoreParts.join(type, [for (final c in partCs) c.text]) : scoreC.text.trim();
          if (!type.accepts(s)) {
            setState(() => error = 'Enter the result as ${type.hint}.');
            return;
          }
          if (askGender && gender == null) {
            setState(() => error = 'Choose your division (Men or Women).');
            return;
          }
          Navigator.pop(ctx, (score: s, rx: rx, notes: notesC.text.trim(), date: date, gender: gender));
        }

        return AlertDialog(
          title: Text(title, style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (description != null && description.isNotEmpty) ...[
                  Text(description, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4)),
                  const SizedBox(height: 14),
                ],
                if (type.usesParts) ...[
                  Text('Score (${type.label})', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < partCs.length; i++) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
                            child: Text(type == ScoreType.time ? ':' : '+',
                                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                          ),
                        Expanded(
                          child: TextField(
                            key: ValueKey('score_part_$i'),
                            controller: partCs[i],
                            autofocus: i == 0,
                            textAlign: TextAlign.center,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                            textInputAction: i == partCs.length - 1 ? TextInputAction.done : TextInputAction.next,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                            decoration: InputDecoration(labelText: ScoreParts.labels(type)[i], hintText: '0'),
                            onSubmitted: (_) => i == partCs.length - 1 ? submit() : null,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                    ),
                ] else
                  TextField(
                    controller: scoreC,
                    autofocus: true,
                    keyboardType: type == ScoreType.other ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Score (${type.label})', hintText: type.hint, errorText: error),
                    onSubmitted: (_) => submit(),
                  ),
                if (askRx) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    segments: const [ButtonSegment(value: true, label: Text('Rx')), ButtonSegment(value: false, label: Text('Scaled'))],
                    selected: {rx},
                    onSelectionChanged: (v) => setState(() => rx = v.first),
                  ),
                ],
                if (askGender) ...[
                  const SizedBox(height: 12),
                  const Text('Division', style: TextStyle(color: Colors.white60, fontSize: 12)),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    emptySelectionAllowed: true,
                    segments: const [ButtonSegment(value: 'male', label: Text('Men')), ButtonSegment(value: 'female', label: Text('Women'))],
                    selected: {?gender},
                    onSelectionChanged: (v) => setState(() => gender = v.isEmpty ? gender : v.first),
                  ),
                ],
                if (askDate) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(DateFormat('EEE d MMM yyyy').format(date)),
                    onPressed: () async {
                      final picked = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2015), lastDate: DateTime.now());
                      if (picked != null) setState(() => date = picked);
                    },
                  ),
                ],
                if (askNotes) ...[
                  const SizedBox(height: 12),
                  TextField(controller: notesC, maxLength: 255, decoration: const InputDecoration(labelText: 'Notes (Optional)')),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: Colors.grey))),
            ElevatedButton(onPressed: submit, child: Text(saveLabel)),
          ],
        );
      },
    ),
  );
}

/// A ranked leaderboard row (Results sheet and Box Challenge).
class LeaderboardTile extends StatelessWidget {
  final Map entry;
  final bool showRx;
  final VoidCallback? onDelete;
  const LeaderboardTile(this.entry, {super.key, this.showRx = false, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final mine = entry['is_mine'] == true;
    final rank = '${entry['rank'] ?? ''}';
    final rx = entry['rx'] != false;
    final medal = switch (rank) { '1' => Colors.amber, '2' => Colors.grey.shade300, '3' => const Color(0xFFCD7F32), _ => Colors.white24 };
    final notes = '${entry['notes'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: cardDecoration(borderOpacity: mine ? 0.7 : 0.15),
      child: ListTile(
        leading: CircleAvatar(
          radius: 16,
          backgroundColor: medal.withValues(alpha: 0.2),
          child: Text(rank, style: TextStyle(color: medal, fontWeight: FontWeight.bold, fontSize: 13)),
        ),
        title: Text('${entry['name'] ?? ''}${mine ? ' (Me)' : ''}',
            style: TextStyle(color: mine ? AppColors.brand : Colors.white, fontWeight: FontWeight.bold)),
        subtitle: notes.isEmpty ? null : Text(notes, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('${entry['score'] ?? ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
          if (showRx) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: (rx ? AppColors.brand : AppColors.water).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(rx ? 'Rx' : 'Scaled', style: TextStyle(color: rx ? AppColors.brand : AppColors.water, fontSize: 10, fontWeight: FontWeight.bold)),
            ),
          ],
          if (onDelete != null) IconButton(icon: const Icon(Icons.delete_outline, size: 20, color: Colors.white38), onPressed: onDelete, tooltip: 'Delete'),
        ]),
      ),
    );
  }
}
