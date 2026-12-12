import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';

/// First-time walkthrough of the member app: a few swipeable pages that explain each
/// part of the home screen. Shown once automatically, and any time from the ? button.
class AppGuideScreen extends StatefulWidget {
  const AppGuideScreen({super.key});

  static String _key(int userId) => 'guide_seen_$userId';

  /// True the first time this member opens the app on this phone.
  static Future<bool> shouldShow(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    return !(prefs.getBool(_key(userId)) ?? false);
  }

  static Future<void> markSeen(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(userId), true);
  }

  static Future<void> open(BuildContext context) {
    // A message bar at the bottom would cover the Next button.
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    return Navigator.push(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => const AppGuideScreen()));
  }

  static const pages = <_GuidePage>[
    _GuidePage(
      Icons.waving_hand_outlined,
      'Welcome To GymOne',
      'Your CrossFit 1000 Hills box in your pocket. This short guide shows you how everything works. '
          'You can open it again any time with the ? button at the top of the home screen.',
    ),
    _GuidePage(
      Icons.event_available,
      'Book Your Classes',
      'Tap "Book A Class" or "Schedule", then tap Today, Tomorrow or any day to see its classes and tap Book. '
          'You can cancel until the class starts. Your next booked class appears on the home screen. Book at least one class each week to keep your 🔥 streak.',
    ),
    _GuidePage(
      Icons.local_fire_department,
      "Today's WOD",
      'Coaches post the Workout Of the Day up to a week ahead. Tap "View WOD" and pick a day to read it, '
          'and "Timer" for a clock (For Time, AMRAP, EMOM, Tabata) during the workout.',
    ),
    _GuidePage(
      Icons.leaderboard,
      'Log Your Result',
      'After the workout, tap "Results", then the "Log Result" button. Pick Rx or Scaled and type your score: '
          'minutes and seconds in two boxes for a time, or rounds and reps for an AMRAP — no ":" needed. '
          'See where you rank and give fist bumps 👊 to the others. Results open on the day of the WOD.',
    ),
    _GuidePage(
      Icons.emoji_events_outlined,
      'Records And Challenges',
      '"Personal Records" keeps your Benchmark WOD times and Barbell PRs. '
          '"Box Challenge" shows the current gym challenge and its leaderboard — join in!',
    ),
    _GuidePage(
      Icons.directions_walk,
      'Steps, Water And Streak',
      'The top box counts your steps and glasses of water for the day. Tap it to set your goals or add water. '
          'The streak shows how many weeks in a row you have trained.',
    ),
    _GuidePage(
      Icons.payments_outlined,
      'Pay With MTN MoMo',
      'To pay or renew, tap "MoMo Pay" on the membership banner. Dial *182*8*1#, enter the merchant code 082381, the amount and your PIN. '
          'Then choose your membership in the app and tap Submit. Your own payment code, shown on that screen, tells the gym the payment is yours. '
          'The transaction ID from the SMS is optional. The gym confirms it and starts your membership.',
    ),
    _GuidePage(
      Icons.account_circle_outlined,
      'Your Profile Picture',
      'Tap your picture at the top right to take a new photo or choose one from your phone. '
          'It helps the coaches recognise you, and shows next to your results.',
    ),
  ];

  @override
  State<AppGuideScreen> createState() => _AppGuideScreenState();
}

class _GuidePage {
  final IconData icon;
  final String title;
  final String text;
  const _GuidePage(this.icon, this.title, this.text);
}

class _AppGuideScreenState extends State<AppGuideScreen> {
  final _controller = PageController();
  int _page = 0;

  bool get _last => _page == AppGuideScreen.pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_last) {
      Navigator.pop(context);
    } else {
      _controller.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    const pages = AppGuideScreen.pages;
    return Scaffold(
      appBar: AppBar(
        title: const Text('How GymOne Works'),
        automaticallyImplyLeading: false,
        actions: [
          if (!_last)
            TextButton(
              key: const ValueKey('guide_skip'),
              onPressed: () => Navigator.pop(context),
              child: const Text('Skip', style: TextStyle(color: Colors.grey)),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(28, 32, 28, 16),
                  child: Column(
                    children: [
                      Container(
                        width: 110,
                        height: 110,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.brand.withValues(alpha: 0.12),
                          border: Border.all(color: AppColors.brand.withValues(alpha: 0.5), width: 2),
                        ),
                        child: Icon(pages[i].icon, size: 54, color: AppColors.brand),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        pages[i].title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.brand, fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        pages[i].text,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 15, height: 1.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < pages.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 18 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: i == _page ? AppColors.brand : Colors.white24,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  key: const ValueKey('guide_next'),
                  onPressed: _next,
                  child: Text(_last ? "Let's Go! 💪" : 'Next'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
