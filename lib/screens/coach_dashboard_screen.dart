import 'package:flutter/material.dart';

import '../app_session.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../theme.dart';
import '../widgets/app_logo.dart';
import 'activity_screen.dart';
import 'attendance_screen.dart';
import 'challenges_screen.dart';
import 'personal_records_screen.dart';
import 'post_wod_screen.dart';
import 'schedule_screen.dart';
import 'wod_screen.dart';
import 'wod_timer_screen.dart';

class CoachDashboardScreen extends StatelessWidget {
  final UserModel user;
  const CoachDashboardScreen({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          const AppLogo(size: 32),
          const SizedBox(width: 10),
          Expanded(child: Text('Coach • ${user.name}', overflow: TextOverflow.ellipsis)),
        ]),
        actions: [IconButton(icon: const Icon(Icons.logout), tooltip: 'Sign Out', onPressed: () => signOut())],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Coach Portal', style: TextStyle(color: AppColors.brand, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          ...staffContentTiles(context, user),
          DashboardTile(Icons.calendar_today, 'My Classes', 'Classes assigned to you, with spots booked', () => open(ScheduleScreen(user: user))),
          DashboardTile(Icons.fact_check_outlined, 'Attendance', 'Members booked into your classes', () => open(const AttendanceScreen())),
          DashboardTile(Icons.timer_outlined, 'WOD Timer', 'For Time, AMRAP, EMOM, Tabata — works offline', () => open(const WodTimerScreen())),
          DashboardTile(Icons.directions_walk, 'My Activity', 'Steps, water and goals', () => open(ActivityScreen(userId: user.id))),
          DashboardTile(Icons.emoji_events_outlined, 'My Personal Records', 'Benchmark WODs and Barbell PRs', () => open(PersonalRecordsScreen(userId: user.id))),
        ],
      ),
    );
  }
}

/// Tiles shared by the coach and admin dashboards for posting content members see.
List<Widget> staffContentTiles(BuildContext context, UserModel user) {
  void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
  return [
    DashboardTile(Icons.edit_calendar, 'Post WOD', 'Post tomorrow\'s WOD the night before', () => open(const PostWodScreen())),
    DashboardTile(Icons.leaderboard, "Today's WOD & Results", 'See the WOD and the daily results sheet', () => open(WodScreen(user: user))),
    DashboardTile(Icons.military_tech_outlined, 'Box Challenge', 'Create challenges and follow the leaderboard', () => open(ChallengesScreen(user: user))),
    DashboardTile(Icons.campaign_outlined, 'Post Box Announcement', 'Shown on every member\'s home screen', () => showAnnouncementDialog(context)),
  ];
}

Future<void> showAnnouncementDialog(BuildContext context) async {
  final titleC = TextEditingController();
  final messageC = TextEditingController();
  String? error;
  var saving = false;
  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Post Box Announcement', style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: titleC, maxLength: 150, decoration: const InputDecoration(labelText: 'Title')),
            TextField(controller: messageC, minLines: 3, maxLines: 8, decoration: const InputDecoration(labelText: 'Message', alignLabelWithHint: true)),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: AppColors.danger))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            onPressed: saving
                ? null
                : () async {
                    if (titleC.text.trim().isEmpty || messageC.text.trim().isEmpty) {
                      setState(() => error = 'Enter a title and a message.');
                      return;
                    }
                    setState(() => saving = true);
                    final ok = await ApiService.postAnnouncement(titleC.text.trim(), messageC.text.trim());
                    if (!ctx.mounted) return;
                    if (ok) {
                      Navigator.pop(ctx);
                      showMessage(context, 'Announcement posted.');
                    } else {
                      setState(() {
                        saving = false;
                        error = ApiService.lastError;
                      });
                    }
                  },
            child: const Text('Post'),
          ),
        ],
      ),
    ),
  );
}

class DashboardTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const DashboardTile(this.icon, this.title, this.subtitle, this.onTap, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: cardDecoration(),
        child: ListTile(
          leading: Icon(icon, color: AppColors.brand),
          title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          trailing: const Icon(Icons.arrow_forward_ios, color: AppColors.brand, size: 16),
          onTap: onTap,
        ),
      );
}
