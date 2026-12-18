import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:gymone_app/main.dart';
import 'package:gymone_app/models/training.dart';
import 'package:gymone_app/models/user_model.dart';
import 'package:gymone_app/screens/app_guide_screen.dart';
import 'package:gymone_app/screens/client_dashboard_screen.dart';
import 'package:gymone_app/screens/login_screen.dart';
import 'package:gymone_app/screens/momo_payment_screen.dart';
import 'package:gymone_app/screens/schedule_screen.dart';
import 'package:gymone_app/widgets/account_menu.dart';
import 'package:gymone_app/widgets/score_dialog.dart';
import 'package:gymone_app/screens/wod_screen.dart';
import 'package:gymone_app/screens/wod_timer_screen.dart';
import 'package:gymone_app/services/api_service.dart';
import 'package:gymone_app/services/local_db.dart';
import 'package:gymone_app/services/step_tracker.dart';
import 'package:gymone_app/services/storage_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('UserModel', () {
    test('parses string flags, nested subscription and legacy member role', () {
      final future = DateTime.now().add(const Duration(days: 10)).toIso8601String().substring(0, 10);
      final u = UserModel.fromJson({
        'id': '7',
        'name': 'Test Member',
        'email': 'member@example.com',
        'role': 'user',
        'member_number': null,
        'subscription': {'is_active': '1', 'expiry_date': future, 'membership_type': 'Monthly'},
      });
      expect(u.id, 7);
      expect(u.role, 'client');
      expect(u.serverRole, 'user');
      expect(u.isMember, isTrue);
      expect(u.isActive, isTrue);
      expect(u.membershipType, 'Monthly');
      expect(u.memberNumber, '');
    });

    test('an active flag with a past expiry date is not active', () {
      final u = UserModel.fromJson({'id': 1, 'role': 'client', 'is_active': 1, 'expiry_date': '2020-01-01'});
      expect(u.isActive, isFalse);
    });
  });

  group('StepMath', () {
    test('Android cumulative counter', () {
      expect(StepMath.delta(previous: null, current: 5000, dropMeansReboot: true), 0);
      expect(StepMath.delta(previous: 5000, current: 5120, dropMeansReboot: true), 120);
      // reboot resets the counter
      expect(StepMath.delta(previous: 5000, current: 40, dropMeansReboot: true), 40);
      // nonsense jump is ignored
      expect(StepMath.delta(previous: 0, current: 500000, dropMeansReboot: true), 0);
    });

    test('iOS counts since boot too: reopening the app never re-adds the total', () {
      // first reading after install/login is only a baseline
      expect(StepMath.delta(previous: null, current: 10000, dropMeansReboot: false), 0);
      // app reopened later: same since-boot total plus 250 new steps
      expect(StepMath.delta(previous: 10000, current: 10250, dropMeansReboot: false), 250);
      expect(StepMath.delta(previous: 10250, current: 10250, dropMeansReboot: false), 0);
      // reboot or 7-day history drop: new baseline, nothing added
      expect(StepMath.delta(previous: 10250, current: 300, dropMeansReboot: false), 0);
    });
  });

  test('goalStreak skips an unfinished today', () {
    DailyActivity d(int steps) => DailyActivity(day: '2026-01-01', steps: steps, stepGoal: 1000);
    expect(goalStreak([d(1200), d(500), d(1500), d(1000), d(200)]), 2);
    expect(goalStreak([d(1200), d(1500), d(1000)]), 3);
    expect(goalStreak([d(100), d(100)]), 0);
  });

  test('WodTimerPlan', () {
    const tabata = WodTimerPlan(TimerMode.tabata);
    expect(tabata.totalSeconds, 240);
    expect(tabata.at(0).isWork, isTrue);
    expect(tabata.at(21).phase, 'REST');
    expect(tabata.at(31).round, 2);
    expect(tabata.at(240).finished, isTrue);

    const amrap = WodTimerPlan(TimerMode.amrap, minutes: 10);
    expect(amrap.at(60).display, 540);

    const emom = WodTimerPlan(TimerMode.emom, minutes: 5);
    expect(emom.at(125).round, 3);
    expect(emom.at(125).display, 55);

    expect(const WodTimerPlan(TimerMode.forTime, minutes: 0).totalSeconds, isNull);
  });

  group('ApiService', () {
    test('falls back to an older action name only on "Unknown API action"', () async {
      final called = <String>[];
      ApiService.client = MockClient((req) async {
        final action = req.url.queryParameters['action']!;
        called.add(action);
        if (action == 'get_classes') return http.Response(jsonEncode({'status': 'error', 'message': 'Unknown API action.'}), 404);
        return http.Response(jsonEncode({'status': 'success', 'classes': [{'id': 1, 'title': 'WOD'}]}), 200);
      });
      final classes = await ApiService.getClasses();
      expect(called, ['get_classes', 'schedule']);
      expect(classes, hasLength(1));
    });

    test('sends the bearer token and clears the session on 401', () async {
      await StorageService.saveToken('abc.def');
      String? auth;
      ApiService.client = MockClient((req) async {
        auth = req.headers['Authorization'];
        return http.Response(jsonEncode({'status': 'error', 'message': 'Your session has expired. Please sign in again.'}), 401);
      });
      expect(await ApiService.me(), isNull);
      expect(auth, 'Bearer abc.def');
      expect(await StorageService.getToken(), isNull);
      expect(ApiService.lastError, contains('expired'));
    });

    test('login stores the token and reports server errors', () async {
      ApiService.client = MockClient((req) async {
        final body = jsonDecode(req.body) as Map;
        if (body['password'] == 'right-password') {
          return http.Response(jsonEncode({'status': 'success', 'token': 'tok.sig', 'user': {'id': 3, 'name': 'A', 'email': 'a@example.com', 'role': 'coach'}}), 200);
        }
        return http.Response(jsonEncode({'status': 'error', 'message': 'The email or password is incorrect.'}), 401);
      });
      expect(await ApiService.login('a@example.com', 'wrong'), isNull);
      expect(ApiService.lastError, 'The email or password is incorrect.');
      final user = await ApiService.login(' A@example.com ', 'right-password');
      expect(user?.isCoach, isTrue);
      expect(await StorageService.getToken(), 'tok.sig');
    });

    test('new members are created with the database role "user"', () async {
      Map? sent;
      ApiService.client = MockClient((req) async {
        sent = jsonDecode(req.body) as Map;
        return http.Response(jsonEncode({'status': 'success', 'user_id': 200}), 200);
      });
      expect(await ApiService.addUser({'name': 'New', 'email': 'new@example.com', 'password': 'longenough', 'role': 'client'}), isTrue);
      expect(sent?['role'], 'user');
      await ApiService.addUser({'name': 'C', 'email': 'c@example.com', 'password': 'longenough', 'role': 'coach'});
      expect(sent?['role'], 'coach');
    });

    test('no invented WOD when none is published', () async {
      ApiService.client = MockClient((req) async {
        final action = req.url.queryParameters['action'];
        if (action == 'get_today_wod') return http.Response(jsonEncode({'status': 'error', 'message': 'Unknown API action.'}), 404);
        return http.Response(jsonEncode({'status': 'success', 'announcements': [{'title': 'Welcome!', 'message': 'Hello'}]}), 200);
      });
      expect(await ApiService.getTodayWod(), isNull);
    });

    test('network failure is reported as offline', () async {
      ApiService.client = MockClient((req) async => throw http.ClientException('no route'));
      expect(await ApiService.bookClass('4'), isFalse);
      expect(ApiService.lastFailureWasNetwork, isTrue);
    });
  });

  group('WeekStreak', () {
    // Thursday 10 Dec 2026
    final now = DateTime(2026, 12, 10, 9);

    test('counts consecutive booked weeks, current week included', () {
      final s = WeekStreak.fromBookings([
        DateTime(2026, 12, 12, 7), // this week (upcoming Saturday)
        DateTime(2026, 12, 1, 6), DateTime(2026, 12, 3, 6), // last week (twice)
        DateTime(2026, 11, 24, 6), // 2 weeks ago
        DateTime(2026, 11, 3, 6), // older, after a gap
      ], now: now);
      expect(s.weeks, 3);
      expect(s.thisWeek, isTrue);
      expect(s.best, 3);
    });

    test('a week without a booking yet does not break the streak', () {
      final s = WeekStreak.fromBookings([DateTime(2026, 12, 2, 6), DateTime(2026, 11, 25, 6)], now: now);
      expect(s.weeks, 2);
      expect(s.thisWeek, isFalse);
    });

    test('a missed week resets it, best is kept', () {
      final s = WeekStreak.fromBookings([DateTime(2026, 11, 24), DateTime(2026, 11, 17), DateTime(2026, 11, 10)], now: now);
      expect(s.weeks, 0);
      expect(s.best, 3);
    });

    test('bookings beyond this week are ignored', () {
      expect(WeekStreak.fromBookings([DateTime(2026, 12, 15)], now: now).weeks, 0);
    });
  });

  test('ScoreType formats match the server', () {
    expect(ScoreType.parse('rounds_reps'), ScoreType.roundsReps);
    expect(ScoreType.roundsReps.key, 'rounds_reps');
    expect(ScoreType.time.accepts('4:35'), isTrue);
    expect(ScoreType.time.accepts('1:02:09'), isTrue);
    expect(ScoreType.time.accepts('4:75'), isFalse);
    expect(ScoreType.time.accepts('275'), isFalse);
    expect(ScoreType.roundsReps.accepts('12+5'), isTrue);
    expect(ScoreType.roundsReps.accepts('12'), isTrue);
    expect(ScoreType.weight.accepts('102.5 kg'), isTrue);
    expect(ScoreType.weight.accepts('0'), isFalse);
    expect(ScoreType.reps.accepts('250'), isTrue);
    expect(ScoreType.reps.accepts('2x5'), isFalse);
    expect(titleCase('my upcoming classes'), 'My Upcoming Classes');
  });

  test('time and rounds + reps are entered as number boxes', () {
    expect(ScoreParts.join(ScoreType.time, ['4', '35']), '4:35');
    expect(ScoreParts.join(ScoreType.time, ['', '95']), '1:35'); // 95 s rolls into minutes
    expect(ScoreParts.join(ScoreType.time, ['62', '3']), '62:03');
    expect(ScoreParts.join(ScoreType.time, ['', '']), '');
    expect(ScoreParts.join(ScoreType.roundsReps, ['12', '5']), '12+5');
    expect(ScoreParts.join(ScoreType.roundsReps, ['12', '']), '12+0');
    expect(ScoreParts.split(ScoreType.time, '4:35'), ['4', '35']);
    expect(ScoreParts.split(ScoreType.time, '1:02:03'), ['62', '03']);
    expect(ScoreParts.split(ScoreType.roundsReps, '12+5'), ['12', '5']);
    expect(ScoreParts.split(ScoreType.roundsReps, '12'), ['12', '0']);
    for (final s in ['4:35', '62:03', '1:35']) {
      expect(ScoreType.time.accepts(s), isTrue, reason: s);
    }
  });

  testWidgets('score dialog: time needs no ":" key', (tester) async {
    ScoreEntry? entry;
    await tester.pumpWidget(CrossFitApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () async => entry = await showScoreDialog(ctx, title: 'Fran', type: ScoreType.time),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Min'), findsOneWidget);
    expect(find.text('Sec'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('score_part_0')), '4');
    await tester.enterText(find.byKey(const ValueKey('score_part_1')), '3:5'); // only digits are kept
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(entry?.score, '4:35');
  });

  test('MoMo: transaction ID is picked out of the SMS', () {
    expect(MomoInfo.extractReference('12345678901'), '12345678901');
    expect(
        MomoInfo.extractReference('*164*S*Y\'ello, you have paid 30000 RWF to CROSSFIT 1000 HILLS (Merchant ID 123456) from 250788123456. '
            'Your new balance: 1200 RWF. Fee was 0 RWF. Financial Transaction Id: 23456789012.'),
        '23456789012');
    expect(MomoInfo.extractReference('Payment done. Ref: AB12CD34EF'), 'AB12CD34EF');
    expect(MomoInfo.extractReference('Paid 5000 RWF from 0788123456 txn 98765432109'), '98765432109');
    expect(MomoInfo.extractReference('hello'), '');
    expect(MomoInfo.fromJson({'merchant_code': '123456', 'ussd': '*182*8*1*123456#'}).ussd, '*182*8*1*123456#');
    expect(MomoInfo.fromJson({}).ussd, '*182*8*1#');
    expect(MomoInfo.fromJson({'merchant_code': '777', 'ussd': 'javascript:x'}).ussd, '*182*8*1#');
    expect(MomoInfo.fromJson({}).merchantCode, '082381');
    expect(const MomoInfo().ussd, '*182*8*1#');
  });

  testWidgets('MoMo Pay: payment code, plan choice, optional transaction ID', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    Map? sent;
    ApiService.client = MockClient((req) async {
      final action = req.url.queryParameters['action'];
      if (action == 'payment_info') {
        return http.Response(
            jsonEncode({
              'status': 'success',
              'merchant_code': '082381',
              'merchant_name': 'CrossFit 1000 Hills',
              'ussd': '*182*8*1#',
              'payment_code': 'CF1K-1002',
              'plans': [
                {'id': 1, 'name': 'Premium Plan', 'summary': 'Unlimited for 1 month', 'price_label': '30,000 RWF'},
                {'id': 2, 'name': 'Punch Card', 'summary': '8 sessions within 2 months', 'price_label': '20,000 RWF'},
              ],
            }),
            200);
      }
      if (action == 'pay') {
        sent = jsonDecode(req.body) as Map;
        return http.Response(jsonEncode({'status': 'success', 'pending': true, 'message': 'Payment sent.'}), 200);
      }
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });
    final user = UserModel.fromJson({'id': 5, 'name': 'Test Member', 'role': 'user', 'phone_number': '+250788123456'});
    await tester.pumpWidget(CrossFitApp(home: MomoPaymentScreen(user: user)));
    await tester.pumpAndSettle();
    expect(find.text('CF1K-1002'), findsOneWidget);
    expect(find.text('082381'), findsOneWidget);
    expect(find.text('*182*8*1#'), findsOneWidget);
    expect(find.text('30,000 RWF'), findsOneWidget); // amount of the pre-selected plan

    // A too-short transaction ID is refused…
    await tester.enterText(find.byKey(const ValueKey('momo_reference')), '123');
    await tester.ensureVisible(find.text('Submit Payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit Payment'));
    await tester.pumpAndSettle();
    expect(find.textContaining('6 to 30'), findsOneWidget);
    expect(sent, isNull);

    // …but it is optional: choose the plan and submit without it.
    await tester.enterText(find.byKey(const ValueKey('momo_reference')), '');
    await tester.ensureVisible(find.byKey(const ValueKey('momo_plan')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('momo_plan')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Punch Card · 20,000 RWF').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submit Payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit Payment'));
    await tester.pumpAndSettle();
    expect(sent?['phone'], '+250788123456');
    expect(sent?.containsKey('reference'), isFalse);
    expect(sent?['plan_id'], 2);
  });

  testWidgets('schedule: days open as drop-downs, Closed is not bookable, cancel sends the booking id', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final tomorrow = dayKey(DateTime.now().add(const Duration(days: 1)));
    Map? cancelled;
    ApiService.client = MockClient((req) async {
      final action = req.url.queryParameters['action'];
      if (action == 'get_classes') {
        return http.Response(
            jsonEncode({
              'status': 'success',
              'classes': [
                {'id': 7, 'title': 'Closed', 'class_time': '$tomorrow 06:00:00', 'capacity': 0, 'booked_count': 0, 'is_closed': true},
                {'id': 8, 'title': 'CrossFit', 'class_time': '$tomorrow 18:00:00', 'capacity': 20, 'booked_count': 5, 'coach_name': 'Coach'},
              ],
            }),
            200);
      }
      if (action == 'get_user_bookings') {
        // The server sends the class id as "id" and the booking's own id as "booking_id".
        return http.Response(
            jsonEncode({
              'status': 'success',
              'bookings': [
                {'booking_id': 42, 'id': 8, 'class_id': 8, 'title': 'CrossFit', 'class_time': '$tomorrow 18:00:00'},
              ],
            }),
            200);
      }
      if (action == 'cancel_booking') {
        cancelled = jsonDecode(req.body) as Map;
        return http.Response(jsonEncode({'status': 'success'}), 200);
      }
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });
    final user = UserModel.fromJson({'id': 5, 'name': 'Test Member', 'role': 'user'});
    await tester.pumpWidget(CrossFitApp(home: ScheduleScreen(user: user)));
    await tester.pumpAndSettle();

    // Today is open (no classes); Tomorrow opens on tap.
    expect(find.text('No classes scheduled on this day.'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    await tester.tap(find.textContaining('Tomorrow ·'));
    await tester.pumpAndSettle();
    expect(find.text('Closed'), findsOneWidget); // the slot's status label; no Book button for it
    expect(find.text('Book'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel booking'));
    await tester.pumpAndSettle();
    expect(cancelled?['booking_id'], 42);
  });

  testWidgets('member deletes their own account from the menu after entering the password', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final sent = <Map>[];
    ApiService.client = MockClient((req) async {
      if (req.url.queryParameters['action'] == 'delete_my_account') {
        final body = jsonDecode(req.body) as Map;
        sent.add(body);
        return body['password'] == 'right-pass'
            ? http.Response(jsonEncode({'status': 'success', 'message': 'Your account has been deleted.'}), 200)
            : http.Response(jsonEncode({'status': 'error', 'message': 'Your password is not correct.'}), 422);
      }
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });
    final member = UserModel.fromJson({'id': 5, 'name': 'Test Member', 'role': 'user'});
    await tester.pumpWidget(CrossFitApp(home: Scaffold(appBar: AppBar(actions: [AccountMenu(user: member)]))));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('account_menu')));
    await tester.pumpAndSettle();
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Terms of Use'), findsOneWidget);
    await tester.tap(find.text('Delete My Account'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('delete_password')), 'wrong');
    await tester.tap(find.byKey(const ValueKey('delete_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Your password is not correct.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('delete_password')), 'right-pass');
    await tester.tap(find.byKey(const ValueKey('delete_confirm')));
    await tester.pumpAndSettle();
    expect(sent.last['password'], 'right-pass');
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('schedule: admin taps a class to see who booked it', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final tomorrow = dayKey(DateTime.now().add(const Duration(days: 1)));
    ApiService.client = MockClient((req) async {
      final action = req.url.queryParameters['action'];
      if (action == 'get_classes') {
        return http.Response(
            jsonEncode({
              'status': 'success',
              'classes': [
                {'id': 8, 'title': 'CrossFit', 'class_time': '$tomorrow 19:00:00', 'capacity': 20, 'booked_count': 2, 'coach_name': 'Coach'},
                {'id': 9, 'title': 'Open Gym', 'class_time': '$tomorrow 20:00:00', 'capacity': 20, 'booked_count': 0},
              ],
            }),
            200);
      }
      if (action == 'get_all_bookings') {
        return http.Response(
            jsonEncode({
              'status': 'success',
              'bookings': [
                {'id': 1, 'user_id': 11, 'class_id': 8, 'user_name': 'Member One', 'class_time': '$tomorrow 19:00:00', 'booked_at': '2026-01-01 08:00:00'},
                {'id': 2, 'user_id': 12, 'class_id': 8, 'user_name': 'Member Two', 'class_time': '$tomorrow 19:00:00', 'booked_at': '2026-01-01 09:00:00'},
              ],
            }),
            200);
      }
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });
    final user = UserModel.fromJson({'id': 1, 'name': 'Admin', 'role': 'admin'});
    await tester.pumpWidget(CrossFitApp(home: ScheduleScreen(user: user)));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Tomorrow ·'));
    await tester.pumpAndSettle();

    expect(find.text('2 members booked · Tap to see who'), findsOneWidget);
    expect(find.text('No bookings yet'), findsOneWidget);
    expect(find.text('Book'), findsNothing);

    await tester.tap(find.text('CrossFit'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 20 spots booked'), findsOneWidget);
    expect(find.text('1. Member One'), findsOneWidget);
    expect(find.text('2. Member Two'), findsOneWidget);
  });

  test("today's and tomorrow's WOD come from the coach's post", () async {
    final today = dayKey(DateTime.now());
    final tomorrow = dayKey(DateTime.now().add(const Duration(days: 1)));
    ApiService.client = MockClient((req) async => http.Response(
        jsonEncode({
          'status': 'success',
          'wod': {'id': 1, 'wod_date': today, 'title': 'Fran', 'details': '21-15-9', 'score_type': 'time'},
          'tomorrow': {'id': 2, 'wod_date': tomorrow, 'title': 'Grace', 'details': '30 C&J', 'score_type': 'time'},
        }),
        200));
    final w = await ApiService.getTodayWods();
    expect(w.today?['title'], 'Fran');
    expect(w.tomorrow?['title'], 'Grace');
  });

  testWidgets('member home fits one phone screen without overflow', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340); // 411 x 891 dp
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final today = dayKey(DateTime.now());
    ApiService.client = MockClient((req) async {
      final body = switch (req.url.queryParameters['action']) {
        'get_today_wod' => {'wod': {'id': 1, 'wod_date': today, 'title': 'Fran', 'details': '21-15-9 Thrusters and Pull-ups', 'score_type': 'time'}, 'tomorrow': null},
        'get_announcements' => {'announcements': [{'title': 'Holiday Hours', 'message': 'Open 8am-12pm.', 'created_at': '2026-12-01 10:00:00'}]},
        'get_streak' => {'streak': {'weeks': 4, 'best': 6, 'this_week': true}},
        'get_user_bookings' => {
            'bookings': [
              {'booking_id': 9, 'id': 3, 'class_id': 3, 'title': 'CrossFit', 'class_time': '${dayKey(DateTime.now().add(const Duration(days: 1)))} 18:00:00', 'coach_name': 'Coach Test'},
            ]
          },
        _ => <String, dynamic>{},
      };
      return http.Response(jsonEncode({'status': 'success', ...body}), 200);
    });
    final user = UserModel.fromJson({'id': 5, 'name': 'Test Member', 'role': 'user', 'is_active': 1, 'expiry_date': '2099-01-01'});
    // Already saw the guide, and already reminded about a profile picture today.
    SharedPreferences.setMockInitialValues({'guide_seen_5': true, 'avatar_reminded_5': DateTime.now().toIso8601String().substring(0, 10)});
    await tester.pumpWidget(CrossFitApp(home: ClientDashboardScreen(user: user)));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final label in ["Today's WOD", 'Results', 'Timer', 'My Upcoming Classes', 'Schedule', 'Personal Records', 'Box Challenge', '📢 Box Announcements', 'Holiday Hours', '4 Wks']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    for (final removed in ['Activity', 'WOD timer', 'Trainers', 'About the box', 'Log my score']) {
      expect(find.text(removed), findsNothing, reason: removed);
    }
    // Everything above the announcements is visible without scrolling.
    final screenHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(tester.getBottomLeft(find.text('Holiday Hours')).dy, lessThan(screenHeight));
    // The next class shows its coach.
    expect(find.textContaining('Coach Test'), findsOneWidget);

    // A small phone (360 x 640 dp) scrolls instead of overflowing.
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('results sheet groups divisions and fist bumps', (tester) async {
    final today = dayKey(DateTime.now());
    final bumps = <int>[];
    ApiService.client = MockClient((req) async {
      final action = req.url.queryParameters['action'];
      if (action == 'toggle_bump') {
        bumps.add((jsonDecode(req.body) as Map)['result_id'] as int);
        return http.Response(jsonEncode({'status': 'success', 'bumps': 4, 'bumped': true}), 200);
      }
      return http.Response(
          jsonEncode({
            'status': 'success',
            'my_gender': 'male',
            'results': [
              {'id': 11, 'name': 'Athlete One', 'score': '143', 'rx': true, 'division': 'Rx - Men', 'rank': 1, 'bumps': 3, 'bumped': false, 'notes': 'Felt strong'},
              {'id': 12, 'name': 'Athlete Two', 'score': '98', 'rx': true, 'division': 'Rx - Women', 'rank': 1, 'bumps': 0, 'bumped': false},
              {'id': 13, 'name': 'Athlete Three', 'score': '80', 'rx': false, 'division': 'Scaled - Men', 'rank': 1, 'bumps': 1, 'bumped': false, 'is_mine': true},
            ],
          }),
          200);
    });
    await tester.pumpWidget(CrossFitApp(home: ResultsScreen(wod: {'id': 1, 'wod_date': today, 'title': 'Strength', 'score_type': 'weight'})));
    await tester.pumpAndSettle();
    expect(find.text('STRENGTH'), findsOneWidget);
    expect(find.text('3 Results • Weight (kg)'), findsOneWidget);
    for (final d in ['RX - MEN', 'RX - WOMEN', 'SCALED - MEN']) {
      expect(find.text(d), findsOneWidget);
    }
    expect(find.text('Felt strong'), findsOneWidget);
    await tester.tap(find.text('👊 3'));
    await tester.pumpAndSettle();
    expect(bumps, [11]);
    expect(find.text('👊 4'), findsOneWidget);
    expect(find.text('Update My Result'), findsOneWidget);
  });

  testWidgets('Log Result is always on the Results sheet', (tester) async {
    ApiService.client = MockClient((req) async => http.Response(jsonEncode({'status': 'success', 'results': []}), 200));
    // Today's WOD: the button opens the score form.
    await tester.pumpWidget(CrossFitApp(home: ResultsScreen(wod: {'id': 1, 'wod_date': dayKey(DateTime.now()), 'title': 'Fran', 'score_type': 'time'})));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('log_result')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('log_result')));
    await tester.pumpAndSettle();
    expect(find.text('Min'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Tomorrow's WOD: the button is still there and explains when results open.
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    await tester.pumpWidget(CrossFitApp(home: ResultsScreen(key: UniqueKey(), wod: {'id': 2, 'wod_date': dayKey(tomorrow), 'title': 'Grace', 'score_type': 'time'})));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('log_result')));
    await tester.pump();
    expect(find.textContaining('You can log your result from that day'), findsOneWidget);
    expect(find.text('Min'), findsNothing);
  });

  testWidgets('first sign-in: member must complete profile before the dashboard', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    Map? sent;
    ApiService.client = MockClient((req) async {
      final action = req.url.queryParameters['action'];
      if (action == 'login') {
        return http.Response(
            jsonEncode({'status': 'success', 'token': 'old.tok', 'user': {'id': 9, 'name': 'New Member', 'email': 'n@example.com', 'role': 'user', 'needs_profile_setup': true}}),
            200);
      }
      if (action == 'complete_profile') {
        sent = jsonDecode(req.body) as Map;
        return http.Response(
            jsonEncode({'status': 'success', 'token': 'new.tok', 'user': {'id': 9, 'name': 'New Member', 'email': 'n@example.com', 'role': 'user', 'needs_profile_setup': false}}),
            200);
      }
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });
    await tester.pumpWidget(const CrossFitApp(home: LoginScreen()));
    await tester.enterText(find.byType(TextField).at(0), 'n@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'temporary1');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(find.text('Complete Your Profile'), findsOneWidget);
    expect(find.byType(ClientDashboardScreen), findsNothing);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '+250788123456');
    // fields.at(1) is the optional birth year: left empty.
    await tester.enterText(fields.at(2), 'temporary1');
    await tester.enterText(fields.at(3), 'myNewPass9');
    await tester.enterText(fields.at(4), 'myNewPass9');
    // The birthday (day and month) is required.
    await tester.ensureVisible(find.text('SAVE AND CONTINUE'));
    await tester.tap(find.text('SAVE AND CONTINUE'));
    await tester.pumpAndSettle();
    expect(find.text('Select the day and month of your birthday.'), findsOneWidget);
    expect(sent, isNull);

    await tester.ensureVisible(find.byKey(const ValueKey('birth_day')));
    await tester.tap(find.byKey(const ValueKey('birth_day')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('14').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('birth_month')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('May').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('SAVE AND CONTINUE'));
    await tester.tap(find.text('SAVE AND CONTINUE'));
    await tester.pumpAndSettle();
    // No picture yet: the app explains why and offers to add one.
    expect(find.text('Add Your Profile Picture'), findsWidgets);
    expect(sent, isNull);
    await tester.tap(find.text('Skip For Now'));
    await tester.pumpAndSettle();

    // The dashboard starts the step counter, whose phone database is unavailable in unit tests.
    tester.takeException();

    // First time in: the guide walks the member through the app.
    expect(find.text('How GymOne Works'), findsOneWidget);
    expect(find.text('Welcome To GymOne'), findsOneWidget);
    for (var i = 1; i < AppGuideScreen.pages.length; i++) {
      await tester.tap(find.byKey(const ValueKey('guide_next')));
      await tester.pumpAndSettle();
    }
    expect(find.text('Your Profile Picture'), findsOneWidget);
    await tester.tap(find.text("Let's Go! 💪"));
    await tester.pumpAndSettle();
    tester.takeException();
    expect(find.text('How GymOne Works'), findsNothing);
    // Still no picture: the reminder follows the guide.
    if (find.text('Later').evaluate().isNotEmpty) {
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
    }

    // The ? button opens the guide again, and Skip closes it.
    await tester.tap(find.byKey(const ValueKey('open_guide')));
    await tester.pumpAndSettle();
    expect(find.text('Welcome To GymOne'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('guide_skip')));
    await tester.pumpAndSettle();
    tester.takeException();
    expect(find.text('How GymOne Works'), findsNothing);
    // Not shown automatically a second time.
    expect(await AppGuideScreen.shouldShow(9), isFalse);

    expect(sent?['phone_number'], '+250788123456');
    expect(sent?['current_password'], 'temporary1');
    expect(sent?['new_password'], 'myNewPass9');
    expect(sent?['birthdate'], '--05-14'); // no year given
    expect(await StorageService.getToken(), 'new.tok');
    expect(find.text('Complete Your Profile'), findsNothing);
    expect(find.byType(ClientDashboardScreen), findsOneWidget);
  });

  testWidgets('login screen validates empty input', (tester) async {
    await tester.pumpWidget(const CrossFitApp(home: LoginScreen()));
    expect(find.text('CROSSFIT 1000 HILLS'), findsOneWidget);
    await tester.tap(find.text('Sign In'));
    await tester.pump();
    expect(find.text('Enter your email and password.'), findsOneWidget);
  });
}
