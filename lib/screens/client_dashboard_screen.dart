import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/training.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/avatar_service.dart';
import '../services/step_tracker.dart';
import '../theme.dart';
import '../widgets/account_menu.dart';
import '../widgets/app_logo.dart';
import '../widgets/common.dart';
import '../widgets/member_avatar.dart';
import '../widgets/membership_banner.dart';
import 'activity_screen.dart';
import 'app_guide_screen.dart';
import 'challenges_screen.dart';
import 'momo_payment_screen.dart';
import 'personal_records_screen.dart';
import 'schedule_screen.dart';
import 'wod_screen.dart';
import 'wod_timer_screen.dart';

/// Member home. Laid out to fit one phone screen without scrolling: Box Announcements
/// take whatever height is left (and scroll inside their own box). On very small screens
/// the whole page scrolls instead.
class ClientDashboardScreen extends StatefulWidget {
  final UserModel user;
  final bool startedOffline;
  const ClientDashboardScreen({super.key, required this.user, this.startedOffline = false});

  @override
  State<ClientDashboardScreen> createState() => _ClientDashboardScreenState();
}

class _ClientDashboardScreenState extends State<ClientDashboardScreen> {
  /// Height the layout needs before Box Announcements are squeezed too small.
  static const _minContentHeight = 700.0;

  late UserModel _user = widget.user;
  Map<String, dynamic>? _wod;
  Map<String, dynamic>? _tomorrowWod;
  List<dynamic> _bookings = [];
  List<dynamic> _announcements = [];
  List<dynamic> _birthdays = [];
  WeekStreak? _streak;
  bool _loading = true;
  bool _offline = false;
  bool _photoChecked = false;

  @override
  void initState() {
    super.initState();
    _offline = widget.startedOffline;
    _refresh();
  }

  Future<void> _refresh() async {
    var offline = false;
    final fresh = await ApiService.me();
    offline |= ApiService.lastFailureWasNetwork;
    final wods = await ApiService.getTodayWods();
    final bookings = await ApiService.getUserBookings();
    offline |= ApiService.lastResultFromCache;
    final streak = await ApiService.getStreak();
    final ann = await ApiService.getAnnouncements();
    final bdays = await ApiService.getBirthdays();
    if (!mounted) return;
    setState(() {
      if (fresh != null) _user = fresh;
      _wod = wods.today;
      _tomorrowWod = wods.tomorrow;
      _bookings = bookings;
      // Older servers have no streak action: work it out from the bookings instead.
      _streak = streak ?? WeekStreak.fromBookings(bookings.whereType<Map>().map((b) => parseClassTime(b['class_time'])).whereType<DateTime>());
      _announcements = ann;
      _birthdays = bdays;
      _offline = offline;
      _loading = false;
    });
    if (!_photoChecked) {
      _photoChecked = true;
      _photoChecks();
    }
  }

  void _open(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)).then((_) => _refresh());

  Future<void> _changePhoto() async {
    final updated = await changeProfilePhoto(context, _user);
    if (updated != null && mounted) setState(() => _user = updated);
  }

  /// Sends a picture taken offline, and once a day reminds members without one.
  Future<void> _photoChecks() async {
    // First time on this phone: the walkthrough comes before anything else.
    if (await AppGuideScreen.shouldShow(_user.id) && mounted) {
      await AppGuideScreen.markSeen(_user.id);
      if (!mounted) return;
      await AppGuideScreen.open(context);
    }
    final sent = await AvatarService.uploadPending(_user.id);
    if (sent != null && mounted) setState(() => _user = sent);
    if (!mounted || _offline || !await AvatarService.shouldRemind(_user) || !mounted) return;
    final add = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Your Profile Picture', style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold)),
        content: const Text('Help your coaches recognise you and put a face next to your results.',
            style: TextStyle(color: Colors.white70, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Later', style: TextStyle(color: Colors.grey))),
          ElevatedButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.photo_camera), label: const Text('Add Photo')),
        ],
      ),
    );
    if (add == true && mounted) await _changePhoto();
  }

  Future<void> _renewMembership() async {
    final paid = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => MomoPaymentScreen(user: _user)));
    if (paid == true && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const AppLogo(size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Welcome Back,', style: TextStyle(color: Colors.grey[400], fontSize: 11)),
                  Text(
                    _user.name,
                    style: const TextStyle(color: AppColors.brand, fontSize: 15, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: MemberAvatar(key: const ValueKey('dashboard_avatar'), user: _user, radius: 18, showCameraBadge: true, onTap: _changePhoto),
          ),
          IconButton(
            key: const ValueKey('open_guide'),
            icon: const Icon(Icons.help_outline),
            tooltip: 'How GymOne Works',
            onPressed: () => AppGuideScreen.open(context),
          ),
          AccountMenu(user: _user),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          // Tall enough: one screen, announcements fill the rest. Small phones: the page scrolls.
          final fits = constraints.maxHeight >= _minContentHeight;
          final column = Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_offline) const OfflineBanner(),
                MembershipBanner(
                    isActive: _user.isActive,
                    expiryDate: _user.membership?.expiryDate.isNotEmpty ?? false ? _user.membership!.expiryDate : _user.expiryDate,
                    plan: _user.membership?.plan.isNotEmpty ?? false ? _user.membership!.plan : _user.membershipType,
                    status: _user.membership,
                    onRenew: _renewMembership),
                const SizedBox(height: 10),
                _stepsBox(),
                const SizedBox(height: 10),
                _wodBox(),
                const SizedBox(height: 10),
                _upcomingClasses(),
                const SizedBox(height: 10),
                _menuRow(),
                const SizedBox(height: 12),
                const SectionTitle('📢 Box Announcements'),
                if (fits) Expanded(child: _announcementsBox()) else SizedBox(height: 260, child: _announcementsBox()),
              ],
            ),
          );
          return RefreshIndicator(
            color: AppColors.brand,
            onRefresh: _refresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: fits ? SizedBox(height: constraints.maxHeight, child: column) : column,
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- Steps box

  Widget _stepsBox() {
    return ListenableBuilder(
      listenable: StepTracker.instance,
      builder: (context, _) {
        final t = StepTracker.instance.today;
        final progress = t.stepGoal == 0 ? 0.0 : (t.steps / t.stepGoal).clamp(0.0, 1.0);
        final streak = _streak;
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _open(ActivityScreen(userId: _user.id)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: cardDecoration(),
            child: Row(
              children: [
                SizedBox(
                  width: 52,
                  height: 52,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 6,
                          backgroundColor: Colors.white10,
                          color: progress >= 1 ? Colors.amber : AppColors.brand,
                        ),
                      ),
                      Icon(Icons.directions_walk, size: 22, color: progress >= 1 ? Colors.amber : AppColors.brand),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(flex: 5, child: _stat(NumberFormat.decimalPattern().format(t.steps), 'Steps • ${(progress * 100).round()}%', AppColors.brand)),
                _divider(),
                Expanded(flex: 4, child: _stat('${t.water}/${t.waterGoal}', 'Water', AppColors.water, icon: Icons.water_drop)),
                _divider(),
                Expanded(
                  flex: 4,
                  child: _stat(
                    streak == null ? '–' : '${streak.weeks} Wk${streak.weeks == 1 ? '' : 's'}',
                    streak == null || streak.thisWeek || streak.weeks == 0 ? 'Streak' : 'Book This Week!',
                    AppColors.streak,
                    icon: Icons.local_fire_department,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _divider() => Container(width: 1, height: 36, margin: const EdgeInsets.symmetric(horizontal: 6), color: Colors.white12);

  Widget _stat(String value, String label, Color color, {IconData? icon}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 15, color: color), const SizedBox(width: 3)],
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(color: color, fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white60, fontSize: 11),
      ),
    ],
  );

  // ---------------------------------------------------------------- WOD box

  Widget _wodBox() {
    final wod = _wod;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: cardDecoration(borderOpacity: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_fire_department, color: AppColors.brand, size: 20),
              const SizedBox(width: 6),
              const Text(
                "Today's WOD",
                style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(width: 8),
              if (wod != null)
                Flexible(
                  child: Text(
                    '• ${wod['title'] ?? ''}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                )
              else
                const Spacer(),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _loading
                ? 'Loading…'
                : wod == null
                ? (_tomorrowWod != null
                      ? "No WOD posted for today. Tomorrow's WOD is up!"
                      : "Today's WOD hasn't been posted yet. Coaches post it the night before.")
                : '${wod['details'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, height: 1.35, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: _wodButton(
                  Icons.visibility_outlined,
                  wod == null && _tomorrowWod != null ? "Tomorrow's WOD" : 'View WOD',
                  () => _open(WodScreen(user: _user, showTomorrow: wod == null && _tomorrowWod != null)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(flex: 4, child: _wodButton(Icons.timer_outlined, 'Timer', () => _open(const WodTimerScreen()))),
              const SizedBox(width: 6),
              Expanded(flex: 4, child: _wodButton(Icons.leaderboard, 'Results', wod == null ? null : () => _open(ResultsScreen(wod: wod)), primary: true)),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _wodButton(IconData icon, String label, VoidCallback? onPressed, {bool primary = false}) {
    final child = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 17), const SizedBox(width: 5), Text(label)]),
    );
    const padding = EdgeInsets.symmetric(horizontal: 6);
    return primary
        ? ElevatedButton(
            style: ElevatedButton.styleFrom(padding: padding, visualDensity: VisualDensity.compact),
            onPressed: onPressed,
            child: child,
          )
        : OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: padding,
              visualDensity: VisualDensity.compact,
              side: BorderSide(color: AppColors.brand.withValues(alpha: 0.4)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: onPressed,
            child: child,
          );
  }

  // ---------------------------------------------------------------- classes

  Widget _upcomingClasses() {
    final upcoming = _bookings.whereType<Map>().where((b) {
      final t = parseClassTime(b['class_time']);
      return t == null || t.isAfter(DateTime.now().subtract(const Duration(hours: 1)));
    }).toList()..sort((a, b) => '${a['class_time']}'.compareTo('${b['class_time']}'));
    final next = upcoming.isEmpty ? null : upcoming.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'My Upcoming Classes',
                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => _open(ScheduleScreen(user: _user)),
              child: const Text('Book A Class'),
            ),
          ],
        ),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _open(ScheduleScreen(user: _user)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: cardDecoration(borderOpacity: next == null ? 0.1 : 0.4),
            child: Row(
              children: [
                Icon(next == null ? Icons.event_busy : Icons.event_available, color: next == null ? Colors.grey : AppColors.brand, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: _loading
                      ? const Text('Loading…', style: TextStyle(color: Colors.white54))
                      : next == null
                      ? const Text('No classes booked. Tap to reserve your spot!', style: TextStyle(color: Colors.white70, fontSize: 13))
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${next['title'] ?? 'CrossFit Class'}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              [
                                formatClassTime(next['class_time']),
                                if ('${next['coach_name'] ?? ''}'.trim().isNotEmpty) 'Coach ${next['coach_name']}',
                              ].join(' · '),
                              key: const ValueKey('next_class_time'),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                          ],
                        ),
                ),
                if (upcoming.length > 1)
                  Text(
                    '+${upcoming.length - 1} More',
                    style: const TextStyle(color: AppColors.brand, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                const Icon(Icons.chevron_right, color: Colors.grey),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- 3 boxes

  Widget _menuRow() {
    final items = <(String, IconData, Widget)>[
      ('Schedule', Icons.calendar_month, ScheduleScreen(user: _user)),
      ('Personal Records', Icons.emoji_events_outlined, PersonalRecordsScreen(userId: _user.id)),
      ('Box Challenge', Icons.military_tech_outlined, ChallengesScreen(user: _user)),
    ];
    // Equal-height boxes even when one label wraps to two lines.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (title, icon, screen)) in items.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _open(screen),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 78),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                  decoration: cardDecoration(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 28, color: AppColors.brand),
                      const SizedBox(height: 6),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- announcements

  Widget _announcementsBox() {
    final birthdays = _birthdays.whereType<Map>().toList();
    final items = _announcements.whereType<Map>().take(10).toList();
    return Container(
      decoration: cardDecoration(borderOpacity: 0.2),
      clipBehavior: Clip.antiAlias,
      child: _loading
          ? const Loading()
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (birthdays.isNotEmpty) ...[
                  Wrap(spacing: 8, runSpacing: 6, children: [for (final b in birthdays.take(6)) _birthdayChip(b)]),
                  const SizedBox(height: 10),
                ],
                if (items.isEmpty) const Text('No recent announcements.', style: TextStyle(color: Colors.white54, fontSize: 13)),
                for (final (i, a) in items.indexed) ...[
                  if (i > 0) const Divider(color: Colors.white10, height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${a['title'] ?? ''}',
                          style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                      ),
                      Text(_shortDate(a['created_at']), style: const TextStyle(color: Colors.white38, fontSize: 11)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('${a['message'] ?? a['text'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35)),
                ],
              ],
            ),
    );
  }

  static String _shortDate(dynamic raw) {
    final d = DateTime.tryParse('${raw ?? ''}'.replaceFirst(' ', 'T'));
    return d == null ? '' : DateFormat('d MMM').format(d);
  }

  Widget _birthdayChip(Map b) {
    final date = DateTime.tryParse('${b['birthdate'] ?? ''}');
    final label = b['date'] ?? (date == null ? '' : DateFormat('d MMM').format(date));
    final today = b['isToday'] == true;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: today ? AppColors.brand : Colors.white12),
      ),
      child: Text(
        '🎂 ${b['name'] ?? ''} · $label',
        style: TextStyle(color: today ? AppColors.brand : Colors.white70, fontSize: 11.5, fontWeight: today ? FontWeight.bold : FontWeight.normal),
      ),
    );
  }
}
