/// Shared types for WODs, Results, Personal Records and Box Challenges.
/// Score formats match the server (includes/features.php).
library;

/// Consecutive weeks (Monday–Sunday) in which the member booked a session.
class WeekStreak {
  final int weeks;
  final int best;

  /// True once a session is booked this week (otherwise the streak continues from last week).
  final bool thisWeek;

  const WeekStreak({required this.weeks, required this.best, required this.thisWeek});

  factory WeekStreak.fromJson(Map<String, dynamic> j) {
    int n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    final weeks = n(j['weeks']);
    return WeekStreak(weeks: weeks, best: n(j['best']) < weeks ? weeks : n(j['best']), thisWeek: j['this_week'] == true || j['this_week'] == 1);
  }

  /// Computes the streak from booking times (used when the server can't be reached).
  factory WeekStreak.fromBookings(Iterable<DateTime> classTimes, {DateTime? now}) {
    final today = now ?? DateTime.now();
    DateTime monday(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));
    final thisMonday = monday(today);
    final nextMonday = DateTime(thisMonday.year, thisMonday.month, thisMonday.day + 7);
    final weeks = {for (final t in classTimes) if (t.isBefore(nextMonday)) monday(t)};

    final booked = weeks.contains(thisMonday);
    var cursor = booked ? thisMonday : DateTime(thisMonday.year, thisMonday.month, thisMonday.day - 7);
    var current = 0;
    while (weeks.contains(cursor)) {
      current++;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 7);
    }

    final sorted = weeks.toList()..sort();
    var best = 0, run = 0;
    DateTime? prev;
    for (final w in sorted) {
      run = prev != null && DateTime(prev.year, prev.month, prev.day + 7) == w ? run + 1 : 1;
      if (run > best) best = run;
      prev = w;
    }
    return WeekStreak(weeks: current, best: best < current ? current : best, thisWeek: booked);
  }
}

/// How a WOD, benchmark or challenge is scored.
enum ScoreType {
  time('For Time', 'minutes and seconds, e.g. 4 min 35 sec'),
  roundsReps('Rounds + Reps', 'rounds and reps, e.g. 12 rounds + 5 reps'),
  reps('Reps', 'total reps, e.g. 250'),
  weight('Weight (kg)', 'kg, e.g. 102.5'),
  other('Other', 'your result');

  final String label;
  final String hint;
  const ScoreType(this.label, this.hint);

  /// The value the server uses.
  String get key => this == roundsReps ? 'rounds_reps' : name;

  static ScoreType parse(dynamic v) {
    final s = '${v ?? ''}'.toLowerCase();
    return ScoreType.values.firstWhere((t) => t.key == s, orElse: () => ScoreType.other);
  }

  /// Quick check before sending (the server validates again).
  bool accepts(String score) {
    final s = score.trim().toLowerCase().replaceAll(',', '.');
    if (s.isEmpty) return false;
    return switch (this) {
      time => RegExp(r'^(\d{1,2}:[0-5]\d:[0-5]\d|\d{1,3}:[0-5]\d)$').hasMatch(s),
      roundsReps => RegExp(r'^\d{1,4}(\s*\+\s*\d{1,4})?$').hasMatch(s),
      reps => RegExp(r'^\d{1,6}$').hasMatch(s),
      weight => RegExp(r'^\d{1,4}(\.\d{1,2})?(\s*kgs?)?$').hasMatch(s) && (double.tryParse(s.replaceAll(RegExp(r'\s*kgs?$'), '')) ?? 0) > 0,
      other => s.length <= 50,
    };
  }
}

extension ScoreTypeParts on ScoreType {
  /// Entered as separate number boxes (minutes : seconds, rounds + reps).
  bool get usesParts => this == ScoreType.time || this == ScoreType.roundsReps;
}

/// Splits a time or rounds + reps score into number boxes and joins them back
/// into the text the server expects ("4:35", "12+5").
class ScoreParts {
  static List<String> labels(ScoreType type) => switch (type) {
        ScoreType.time => const ['Min', 'Sec'],
        ScoreType.roundsReps => const ['Rounds', 'Reps'],
        _ => const ['Score'],
      };

  /// "4:35" -> ["4", "35"], "1:02:03" -> ["62", "03"], "12+5" -> ["12", "5"].
  static List<String> split(ScoreType type, String score) {
    final s = score.trim();
    if (!type.usesParts) return [s];
    if (s.isEmpty) return const [];
    if (type == ScoreType.time) {
      final p = s.split(':').map((e) => int.tryParse(e.trim())).toList();
      if (p.contains(null) || p.length < 2 || p.length > 3) return const [];
      final total = p.length == 3 ? p[0]! * 3600 + p[1]! * 60 + p[2]! : p[0]! * 60 + p[1]!;
      return ['${total ~/ 60}', (total % 60).toString().padLeft(2, '0')];
    }
    final p = s.split('+').map((e) => int.tryParse(e.trim())).toList();
    if (p.contains(null) || p.isEmpty || p.length > 2) return const [];
    return ['${p[0]}', '${p.length == 2 ? p[1] : 0}'];
  }

  /// Joins the boxes. Empty boxes count as 0; seconds over 59 roll into minutes.
  /// Returns '' when nothing was entered.
  static String join(ScoreType type, List<String> parts) {
    final n = parts.map((p) => int.tryParse(p.trim()) ?? 0).toList();
    if (n.every((v) => v == 0)) return '';
    if (type == ScoreType.time) {
      final total = n[0] * 60 + n[1];
      return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
    }
    return '${n[0]}+${n[1]}';
  }
}

/// Capitalises the first letter of every word ("my upcoming classes" -> "My Upcoming Classes").
String titleCase(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
