import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/local_db.dart' show dayKey;
import '../theme.dart';
import '../widgets/common.dart';

/// Class schedule. Members can book and cancel; coaches and admins tap a class to see who booked it.
class ScheduleScreen extends StatefulWidget {
  final UserModel user;
  const ScheduleScreen({super.key, required this.user});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  List<Map<String, dynamic>> _classes = [];
  Map<String, int> _bookingByClass = {}; // class_id -> booking_id
  Map<String, List<Map<String, dynamic>>> _attendees = {}; // staff: class_id -> who booked
  bool _loading = true;
  bool _offline = false;
  bool _showPast = false;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final classes = await ApiService.getClasses();
    var offline = ApiService.lastResultFromCache;
    final bookings = <String, int>{};
    final attendees = <String, List<Map<String, dynamic>>>{};
    if (!widget.user.isMember) {
      // Admin: every booking. Coach: bookings for their own classes.
      for (final b in await ApiService.getAllBookings()) {
        if (b is Map) attendees.putIfAbsent('${b['class_id']}', () => []).add(Map<String, dynamic>.from(b));
      }
      offline = offline || ApiService.lastResultFromCache;
    }
    if (widget.user.isMember) {
      for (final b in await ApiService.getUserBookings()) {
        if (b is Map) bookings['${b['class_id']}'] = int.tryParse('${b['booking_id']}') ?? 0; // b['id'] is the class id
      }
      offline = offline || ApiService.lastResultFromCache;
    }
    if (!mounted) return;
    setState(() {
      _classes = classes.whereType<Map>().map((c) => Map<String, dynamic>.from(c)).toList()
        ..sort((a, b) => '${a['class_time']}'.compareTo('${b['class_time']}'));
      _bookingByClass = bookings;
      _attendees = attendees;
      _offline = offline;
      _loading = false;
    });
  }

  Future<void> _book(Map<String, dynamic> c) async {
    final id = '${c['id']}';
    setState(() => _busy.add(id));
    final ok = await ApiService.bookClass(id);
    if (!mounted) return;
    setState(() => _busy.remove(id));
    showMessage(context, ok ? 'Your place is reserved. See you at the gym! 🏋️' : ApiService.lastError, error: !ok);
    _load();
  }

  Future<void> _cancel(Map<String, dynamic> c) async {
    final id = '${c['id']}';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Booking?'),
        content: Text('Free your spot in ${c['title'] ?? 'this class'} (${formatClassTime(c['class_time'])}) for someone else?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel booking'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _busy.add(id));
    final ok = await ApiService.cancelBooking(_bookingByClass[id] ?? 0);
    if (!mounted) return;
    setState(() => _busy.remove(id));
    showMessage(context, ok ? 'Booking cancelled.' : ApiService.lastError, error: !ok);
    _load();
  }

  /// Staff: the list of members booked into one class.
  void _showAttendees(Map<String, dynamic> c) {
    final list = [...?_attendees['${c['id']}']]
      ..sort((a, b) => '${a['booked_at'] ?? ''}'.compareTo('${b['booked_at'] ?? ''}'));
    final count = int.tryParse('${c['booked_count'] ?? ''}') ?? list.length;
    final capacity = int.tryParse('${c['capacity'] ?? ''}');
    final coach = c['coach_name'] ?? c['coach'];
    final notMine = widget.user.isCoach && '${c['coach_id']}' != '${widget.user.id}';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${c['title'] ?? 'Class'}', style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 4),
                Text(
                  [formatClassTime(c['class_time']), if (coach != null && '$coach'.isNotEmpty) 'Coach: $coach'].join(' · '),
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Text(
                  capacity == null ? '$count booked' : '$count of $capacity spots booked',
                  key: const Key('attendees_count'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                const Divider(color: Colors.white24),
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      count == 0
                          ? 'No one has booked this class yet.'
                          : notMine
                              ? 'You can see the names for your own classes only.'
                              : _offline
                                  ? 'Names are not available offline. Pull down to refresh when connected.'
                                  : 'Names could not be loaded. Pull down on the schedule to refresh.',
                      style: const TextStyle(color: Colors.white54),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final b = list[i];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: _PersonAvatar(name: '${b['user_name'] ?? ''}', url: '${b['user_avatar'] ?? ''}'),
                          title: Text('${i + 1}. ${b['user_name'] ?? 'Member #${b['user_id']}'}', style: const TextStyle(color: Colors.white, fontSize: 15)),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // Group classes by day. Without "past", earlier days are hidden (today's finished classes stay, greyed).
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final c in _classes) {
      final t = parseClassTime(c['class_time']);
      if (t == null) continue;
      if (!_showPast && t.isBefore(today)) continue;
      byDay.putIfAbsent(dayKey(t), () => []).add(c);
    }
    // Today and the coming week are always listed, so a member sees "no classes" rather than a gap.
    for (var i = 0; i < 7; i++) {
      byDay.putIfAbsent(dayKey(today.add(Duration(days: i))), () => []);
    }
    final days = byDay.keys.toList()..sort();
    final membership = widget.user.membership;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.user.isCoach ? 'My Classes' : 'Class Schedule'),
        actions: [
          IconButton(
            tooltip: _showPast ? 'Hide past classes' : 'Show past classes',
            icon: Icon(_showPast ? Icons.history_toggle_off : Icons.history),
            onPressed: () => setState(() => _showPast = !_showPast),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.brand,
        onRefresh: _load,
        child: _loading
            ? ListView(children: const [Loading()])
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_offline) const OfflineBanner(),
                  if (widget.user.isMember && membership != null && membership.summary.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: cardDecoration(borderOpacity: 0.3),
                      child: Row(
                        children: [
                          Icon(
                            membership.frozen ? Icons.pause_circle : Icons.card_membership,
                            color: membership.active ? AppColors.brand : AppColors.danger,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(membership.summary, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                          ),
                        ],
                      ),
                    ),
                  if (_classes.isEmpty && ApiService.lastError.isNotEmpty && !_offline) InfoCard(ApiService.lastError),
                  for (final key in days) _dayTile(key, byDay[key]!, today),
                ],
              ),
      ),
    );
  }

  /// One day as a drop-down: Today starts open, the other days open on tap.
  Widget _dayTile(String key, List<Map<String, dynamic>> classes, DateTime today) {
    final date = DateTime.parse(key);
    final label = formatDayHeader(date);
    final isToday = key == dayKey(today);
    final bookedHere = classes.where((c) => _bookingByClass.containsKey('${c['id']}')).length;
    final open = classes.where((c) => !_isClosed(c)).length;
    final subtitle = classes.isEmpty
        ? 'No classes'
        : ['$open class${open == 1 ? '' : 'es'}', if (bookedHere > 0) '$bookedHere booked'].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: cardDecoration(borderOpacity: isToday ? 0.6 : 0.2),
      clipBehavior: Clip.antiAlias,
      // The tile paints its tap ripple on this transparent Material, above the card colour.
      child: Material(
        type: MaterialType.transparency,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('day_$key'),
            initiallyExpanded: isToday,
            iconColor: AppColors.brand,
            collapsedIconColor: Colors.white54,
            title: Text(
              label == 'Today' || label == 'Tomorrow' ? '$label · ${DateFormat('EEE d MMM').format(date)}' : label,
              style: TextStyle(color: isToday ? AppColors.brand : Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
            ),
            subtitle: Text(subtitle, style: TextStyle(color: bookedHere > 0 ? AppColors.brand : Colors.white54, fontSize: 12)),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            children: [
              if (classes.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('No classes scheduled on this day.', style: TextStyle(color: Colors.white54)),
                )
              else
                for (final c in classes) _classCard(c),
            ],
          ),
        ),
      ),
    );
  }

  static bool _isClosed(Map<String, dynamic> c) =>
      c['is_closed'] == true || c['is_closed'] == 1 || '${c['title'] ?? ''}'.trim().toLowerCase() == 'closed';

  Widget _classCard(Map<String, dynamic> c) {
    final id = '${c['id']}';
    final booked = _bookingByClass.containsKey(id);
    final capacity = int.tryParse('${c['capacity'] ?? ''}');
    final count = int.tryParse('${c['booked_count'] ?? ''}');
    final spots = int.tryParse('${c['available_spots'] ?? ''}') ?? (capacity != null && count != null ? capacity - count : null);
    final full = c['is_full'] == true || c['is_full'] == 1 || (spots != null && spots <= 0);
    final t = parseClassTime(c['class_time']);
    final past = t != null && t.isBefore(DateTime.now());
    final coach = c['coach_name'] ?? c['coach'];
    final closed = _isClosed(c);

    if (closed) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: cardDecoration(borderOpacity: 0.1),
        child: Row(
          children: [
            const Icon(Icons.block, color: Colors.white38, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${t == null ? '' : DateFormat('HH:mm').format(t)}  ${c['title'] ?? 'Closed'}',
                style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.bold),
              ),
            ),
            const Text('Closed', style: TextStyle(color: Colors.white38, fontSize: 12)),
          ],
        ),
      );
    }

    Widget? action;
    if (widget.user.isMember && !past) {
      if (_busy.contains(id)) {
        action = const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brand));
      } else if (booked) {
        action = OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.danger,
            side: const BorderSide(color: AppColors.danger),
          ),
          onPressed: _offline ? null : () => _cancel(c),
          child: const Text('Cancel'),
        );
      } else {
        action = ElevatedButton(onPressed: full || _offline ? null : () => _book(c), child: Text(full ? 'Full' : 'Book'));
      }
    }

    final staff = !widget.user.isMember;
    if (staff) {
      action = const Icon(Icons.people_alt_outlined, color: Colors.white54, size: 22);
    }

    final card = Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: cardDecoration(borderOpacity: booked ? 0.9 : 0.25),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${c['title'] ?? c['name'] ?? 'CrossFit Class'}',
                        style: TextStyle(color: past ? Colors.grey : AppColors.brand, fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                    if (booked) ...[const SizedBox(width: 8), const Icon(Icons.check_circle, color: AppColors.brand, size: 16)],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  t == null ? '${c['class_time'] ?? ''}' : formatClassTime(c['class_time']).split('• ').last,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                if (coach != null && '$coach'.isNotEmpty) Text('Coach: $coach', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                if (spots != null && capacity != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: LinearProgressIndicator(
                            value: capacity == 0 ? 1 : ((capacity - spots) / capacity).clamp(0.0, 1.0),
                            backgroundColor: Colors.white10,
                            color: full ? AppColors.danger : AppColors.brand,
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          flex: 2,
                          child: Text(
                            full ? 'Full' : '$spots/$capacity left',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: full ? AppColors.danger : Colors.white54, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (staff)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      (count ?? 0) == 0 ? 'No bookings yet' : '${count == 1 ? '1 member' : '$count members'} booked · Tap to see who',
                      style: TextStyle(color: (count ?? 0) == 0 ? Colors.white38 : AppColors.brand, fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 12), action],
        ],
      ),
    );
    if (!staff) return card;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _showAttendees(c), child: card);
  }
}

/// A member's picture, or their initial when they have none.
class _PersonAvatar extends StatelessWidget {
  final String name;
  final String url;
  const _PersonAvatar({required this.name, required this.url});

  @override
  Widget build(BuildContext context) {
    final image = url.startsWith('http') ? NetworkImage(url) : null;
    final n = name.trim();
    return CircleAvatar(
      radius: 18,
      backgroundColor: AppColors.brandStrong,
      foregroundImage: image,
      onForegroundImageError: image == null ? null : (_, _) {},
      child: Text(n.isEmpty ? '?' : n[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
    );
  }
}
