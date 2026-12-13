import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/training.dart';
import '../models/user_model.dart';
import 'local_db.dart';
import 'storage_service.dart';

/// Client for https://crossfit1000hills.com/calendar/api.php
///
/// * `login` returns a signed token; it is stored on the device and sent as
///   `Authorization: Bearer <token>` on every other request. The server identifies the
///   member from the token.
/// * A 401 response means the session expired or the password changed: the token is
///   cleared and the user must sign in again.
/// * Server versions have used different action names (e.g. `get_classes` vs
///   `schedule`). Each call lists the names to try; the next one is only tried when the
///   server answers "Unknown API action".
/// * List calls are cached on the device so the app keeps working offline.
class ApiService {
  static const String baseUrl = 'https://crossfit1000hills.com/calendar/api.php';
  static const String siteUrl = 'https://crossfit1000hills.com/calendar';
  static const String privacyUrl = '$siteUrl/privacy.php';
  static const String termsUrl = '$siteUrl/terms.php';
  static const String deleteAccountUrl = '$siteUrl/delete-account.php';
  static const Duration timeoutDuration = Duration(seconds: 15);

  /// Last error message from the server, for showing to the user.
  static String lastError = '';

  /// True when the last failure was "no connection" rather than a server refusal.
  static bool lastFailureWasNetwork = false;

  /// True when the last list was served from the offline cache.
  static bool lastResultFromCache = false;

  /// Notified when the server rejects the session, so the UI can return to sign-in.
  static final ValueNotifier<int> sessionExpired = ValueNotifier(0);

  @visibleForTesting
  static http.Client client = http.Client();

  static final _unknownAction = RegExp(r'(unknown|invalid) api action', caseSensitive: false);

  // ------------------------------------------------------------------ helpers

  static Uri _uri(String action, [Map<String, String>? params]) =>
      Uri.parse(baseUrl).replace(queryParameters: {'action': action, ...?params});

  static Future<Map<String, String>> _headers() async {
    final token = await StorageService.getToken();
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static Future<_Reply> _send(String method, String action, Map<String, String>? query, Map<String, dynamic>? body,
      {http.MultipartFile? file}) async {
    try {
      final headers = await _headers();
      final http.Response response;
      if (file != null) {
        // Uploads: multipart/form-data with the other fields as plain form fields.
        final request = http.MultipartRequest('POST', _uri(action, query))
          ..headers.addAll(headers..remove('Content-Type'))
          ..fields.addAll({for (final e in (body ?? const {}).entries) e.key: '${e.value}'})
          ..files.add(file);
        response = await http.Response.fromStream(await client.send(request).timeout(const Duration(seconds: 60)));
      } else {
        response = method == 'GET'
            ? await client.get(_uri(action, query), headers: headers).timeout(timeoutDuration)
            : await client.post(_uri(action, query), headers: headers, body: jsonEncode(body ?? {})).timeout(timeoutDuration);
      }
      Map<String, dynamic>? data;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } on FormatException {
        data = null;
      }
      return _Reply(response.statusCode, data);
    } on TimeoutException {
      return const _Reply.network();
    } on http.ClientException {
      return const _Reply.network();
    } catch (e) {
      // SocketException / HandshakeException etc. (dart:io types aren't available on web).
      return const _Reply.network();
    }
  }

  /// Tries each action name in turn; returns the decoded body on success, otherwise null
  /// with [lastError] set.
  static Future<Map<String, dynamic>?> _call(String method, List<String> actions,
      {Map<String, String>? query, Map<String, dynamic>? body, http.MultipartFile? file}) async {
    late _Reply reply;
    for (final action in actions) {
      reply = await _send(method, action, query, body, file: file);
      final unknown = reply.status == 404 && _unknownAction.hasMatch(reply.message);
      if (!unknown) break;
    }

    lastFailureWasNetwork = reply.network;
    if (reply.network) {
      lastError = 'Unable to reach the server. Check your internet connection.';
      return null;
    }
    if (reply.status == 401 && actions.first != 'login') {
      await StorageService.clearSession();
      sessionExpired.value++;
    }
    final data = reply.data;
    if (reply.status == 404 && _unknownAction.hasMatch(reply.message)) {
      lastError = 'This feature is not available on the server yet. Please try again after the website update.';
      return null;
    }
    if (reply.status < 200 || reply.status >= 300 || data == null || data['status'] != 'success') {
      lastError = reply.message.isNotEmpty ? reply.message : 'Request failed (${reply.status}). Please try again.';
      return null;
    }
    lastError = '';
    return data;
  }

  /// GET a list. Fresh data is cached; when offline the cached copy is returned.
  static Future<List<dynamic>> _list(List<String> actions, String key, {Map<String, String>? query, String? cacheKey}) async {
    lastResultFromCache = false;
    final data = await _call('GET', actions, query: query);
    final ck = cacheKey ?? actions.first;
    if (data != null) {
      final list = data[key] is List ? data[key] as List<dynamic> : <dynamic>[];
      try {
        await LocalDb.putCache(ck, list);
      } catch (_) {/* cache is best-effort */}
      return list;
    }
    if (lastFailureWasNetwork) {
      try {
        final cached = await LocalDb.getCache(ck);
        if (cached?.value is List) {
          lastResultFromCache = true;
          return cached!.value as List<dynamic>;
        }
      } catch (_) {}
    }
    return [];
  }

  /// GET a JSON object. Fresh data is cached; when offline the cached copy is returned.
  static Future<Map<String, dynamic>?> _object(String action, {Map<String, String>? query, required String cacheKey}) async {
    lastResultFromCache = false;
    final data = await _call('GET', [action], query: query);
    if (data != null) {
      try {
        await LocalDb.putCache(cacheKey, data);
      } catch (_) {/* cache is best-effort */}
      return data;
    }
    if (lastFailureWasNetwork) {
      try {
        final cached = await LocalDb.getCache(cacheKey);
        if (cached?.value is Map) {
          lastResultFromCache = true;
          return Map<String, dynamic>.from(cached!.value as Map);
        }
      } catch (_) {}
    }
    return null;
  }

  static Map<String, dynamic>? _asMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : null;

  /// The server stores members with role `user` in some versions and `client` in
  /// others; send back whichever the server uses.
  static String serverRoleFor(String role, {String? existingServerRole}) {
    if (role != 'client') return role;
    if (existingServerRole != null && UserModel.memberRoleNames.contains(existingServerRole)) return existingServerRole;
    return _memberRoleName;
  }

  /// The live database stores members as `user` (users.role is ENUM('user','coach','admin')).
  static String _memberRoleName = 'user';

  // ------------------------------------------------------------ authentication

  /// Signs in. Requires a network connection: there is no offline sign-in,
  /// because a cached profile can't prove the password is correct.
  static Future<UserModel?> login(String email, String password) async {
    final data = await _call('POST', ['login'], body: {'email': email.trim().toLowerCase(), 'password': password});
    if (data == null) return null;
    if (data['token'] is! String || data['user'] is! Map) {
      lastError = 'The server did not return a session. Please contact the gym.';
      return null;
    }
    final userJson = Map<String, dynamic>.from(data['user']);
    await StorageService.saveToken(data['token'] as String);
    await StorageService.cacheUserSession(userJson);
    return UserModel.fromJson(userJson);
  }

  /// First sign-in: saves phone, birthdate and a new password. The server returns a new
  /// token (the old one stops working when the password changes). Returns the updated user.
  static Future<UserModel?> completeProfile({
    required String phone,
    required String birthdate,
    required String currentPassword,
    required String newPassword,
  }) async {
    final data = await _call('POST', ['complete_profile'], body: {
      'phone_number': phone,
      'birthdate': birthdate,
      'current_password': currentPassword,
      'new_password': newPassword,
      'confirm_password': newPassword,
    });
    if (data == null) return null;
    if (data['token'] is String) await StorageService.saveToken(data['token'] as String);
    if (data['user'] is! Map) return null;
    final userJson = Map<String, dynamic>.from(data['user']);
    await StorageService.cacheUserSession(userJson);
    return UserModel.fromJson(userJson);
  }

  static Future<void> logout() async {
    await StorageService.clearSession();
    try {
      await LocalDb.clearCache();
    } catch (_) {}
  }

  /// The signed-in user's fresh profile (null if signed out / expired / offline).
  static Future<UserModel?> me() async {
    final data = await _call('GET', ['me', 'profile']);
    if (data?['user'] is! Map) return null;
    final json = Map<String, dynamic>.from(data!['user']);
    if (data['subscription'] is Map && json['subscription'] == null) json['subscription'] = data['subscription'];
    await StorageService.cacheUserSession(json);
    return UserModel.fromJson(json);
  }

  /// Sends a new profile picture (JPEG bytes). Returns the updated user.
  static Future<UserModel?> uploadAvatar(List<int> jpegBytes) async {
    final data = await _call('POST', ['upload_avatar'],
        file: http.MultipartFile.fromBytes('photo', jpegBytes, filename: 'avatar.jpg'));
    if (data?['user'] is! Map) return null;
    final userJson = Map<String, dynamic>.from(data!['user']);
    await StorageService.cacheUserSession(userJson);
    return UserModel.fromJson(userJson);
  }

  // ------------------------------------------------------------------ payments

  /// How to pay the gym with MTN MoMo Pay (merchant code and the code to dial).
  /// Falls back to the standard MoMo Pay menu if the server doesn't say.
  static Future<MomoInfo> getPaymentInfo() async {
    final data = await _object('payment_info', cacheKey: 'payment_info');
    return MomoInfo.fromJson(data ?? const {});
  }

  /// Member: submits a MoMo payment for the gym to confirm (status stays pending).
  /// Admin: pass the member's [userId] to record a verified payment immediately.
  static Future<Map<String, dynamic>?> pay({required String userId, required String phone, String? reference, int? planId}) {
    return _call('POST', ['pay'], body: {
      'user_id': userId, // ignored by the server unless the caller is an admin
      'phone': phone,
      if (reference != null && reference.isNotEmpty) 'reference': reference,
      if (planId != null && planId > 0) 'plan_id': planId,
    });
  }

  /// Admin: payments waiting for confirmation.
  static Future<List<dynamic>> getPaymentRequests() async => (await _call('GET', ['payment_requests']))?['requests'] as List<dynamic>? ?? [];

  static Future<bool> approvePayment(int requestId) async => await _call('POST', ['approve_payment'], body: {'request_id': requestId}) != null;

  static Future<bool> rejectPayment(int requestId, {String note = ''}) async =>
      await _call('POST', ['reject_payment'], body: {'request_id': requestId, 'note': note}) != null;

  /// Admin: set a member's plan and expiry date directly.
  static Future<bool> updateSubscription({required int userId, required String expiryDate, String membershipType = 'Monthly', double amount = 0}) async =>
      await _call('POST', ['update_subscription'], body: {
        'user_id': userId,
        'expiry_date': expiryDate,
        'membership_type': membershipType,
        'amount': amount,
        'payment_method': 'MoMo',
      }) !=
      null;

  // --------------------------------------------------------------- admin users

  static Future<List<UserModel>> getUsers() async {
    final list = await _list(['get_users'], 'users');
    final users = list.whereType<Map>().map((u) => UserModel.fromJson(Map<String, dynamic>.from(u))).toList();
    final memberRole = users.map((u) => u.serverRole).firstWhere(UserModel.memberRoleNames.contains, orElse: () => '');
    if (memberRole.isNotEmpty) _memberRoleName = memberRole;
    return users;
  }

  static Future<UserModel?> getUser(String userId) async {
    final data = await _call('GET', ['get_user'], query: {'id': userId, 'user_id': userId});
    if (data?['user'] is Map) return UserModel.fromJson(Map<String, dynamic>.from(data!['user']));
    if (lastFailureWasNetwork) return null;
    // Older servers have no get_user: fall back to the full list.
    final users = await getUsers();
    for (final u in users) {
      if (u.id.toString() == userId) return u;
    }
    return null;
  }

  static Future<bool> addUser(Map<String, dynamic> userData) async {
    final body = Map<String, dynamic>.from(userData);
    body['role'] = serverRoleFor(body['role']?.toString() ?? 'client');
    return await _call('POST', ['add_user', 'register'], body: body) != null;
  }

  static Future<bool> updateUser(UserModel original, Map<String, dynamic> changes) async {
    final body = {
      'id': original.id,
      'user_id': original.id,
      ...changes,
    };
    body['role'] = serverRoleFor(body['role']?.toString() ?? original.role, existingServerRole: original.serverRole);
    return await _call('POST', ['update_user'], body: body) != null;
  }

  static Future<bool> deleteUser(String userId) async =>
      await _call('POST', ['delete_user'], body: {'user_id': int.tryParse(userId) ?? userId, 'id': int.tryParse(userId) ?? userId}) != null;

  // ------------------------------------------------------------ gym content

  /// Today's WOD, posted by a coach. Null when it hasn't been posted (never an invented workout).
  static Future<Map<String, dynamic>?> getTodayWod() async => (await getTodayWods()).today;

  /// Today's WOD and, once coaches have posted it the night before, tomorrow's.
  static Future<({Map<String, dynamic>? today, Map<String, dynamic>? tomorrow})> getTodayWods() async {
    final data = await _object('get_today_wod', cacheKey: 'wod_today');
    // A cached copy from yesterday must not be shown as today's WOD.
    final today = dayKey(DateTime.now());
    Map<String, dynamic>? pick(dynamic v) {
      final m = _asMap(v);
      if (m == null) return null;
      final date = '${m['wod_date'] ?? m['date'] ?? ''}';
      return date.isEmpty || date.compareTo(today) >= 0 ? m : null;
    }

    final wod = pick(data?['wod']);
    final tomorrow = pick(data?['tomorrow']);
    // An older cache may hold tomorrow's WOD that is now today's.
    if (wod == null && tomorrow != null && '${tomorrow['wod_date']}' == today) return (today: tomorrow, tomorrow: null);
    return (today: wod, tomorrow: tomorrow);
  }

  /// The WODs posted for today and the coming week, by date (YYYY-MM-DD).
  /// Older servers only send today and tomorrow.
  static Future<Map<String, Map<String, dynamic>>> getWeekWods() async {
    final data = await _object('get_today_wod', cacheKey: 'wod_today');
    final today = dayKey(DateTime.now());
    final out = <String, Map<String, dynamic>>{};
    for (final v in [...(data?['week'] is List ? data!['week'] as List : const []), data?['wod'], data?['tomorrow']]) {
      final m = _asMap(v);
      final date = '${m?['wod_date'] ?? ''}';
      if (m != null && date.compareTo(today) >= 0) out[date] = m;
    }
    return out;
  }

  /// Coaches: the programmed WODs (last 14 days and ahead).
  static Future<List<dynamic>> getWods() => _list(['get_wods'], 'wods');

  static Future<bool> saveWod({required String date, required String title, required String details, required String scoreType}) async =>
      await _call('POST', ['save_wod'], body: {'wod_date': date, 'title': title, 'details': details, 'score_type': scoreType}) != null;

  static Future<bool> deleteWod(int id) async => await _call('POST', ['delete_wod'], body: {'id': id}) != null;

  /// The results sheet for a WOD: `{wod: {...}, results: [...]}`.
  static Future<Map<String, dynamic>?> getWodResults(int wodId) =>
      _object('get_wod_results', query: {'wod_id': '$wodId'}, cacheKey: 'wod_results_$wodId');

  /// Saves (or replaces) my result. [gender] ('male'/'female') sets my division (Rx - Men, …).
  /// Returns the updated, ranked results, or null.
  static Future<List<dynamic>?> saveWodResult({required int wodId, required String score, required bool rx, String notes = '', String? gender}) async {
    final data = await _call('POST', ['save_wod_result'], body: {'wod_id': wodId, 'score': score, 'rx': rx, 'notes': notes, 'gender': ?gender});
    return data == null ? null : (data['results'] as List<dynamic>? ?? []);
  }

  /// Fist bump a result (or take it back). Returns the new count and whether I bumped it.
  static Future<({int bumps, bool bumped})?> toggleBump(int resultId) async {
    final data = await _call('POST', ['toggle_bump'], body: {'result_id': resultId});
    if (data == null) return null;
    return (bumps: int.tryParse('${data['bumps']}') ?? 0, bumped: data['bumped'] == true);
  }

  /// My logged results, newest first (History).
  static Future<List<dynamic>> getMyResults() => _list(['get_my_results'], 'results', cacheKey: 'my_results');

  static Future<bool> deleteWodResult(int id) async => await _call('POST', ['delete_wod_result'], body: {'id': id}) != null;

  /// Personal records: `{movements: [...with best], records: [...]}`.
  static Future<Map<String, dynamic>?> getPersonalRecords() => _object('get_prs', cacheKey: 'prs');

  static Future<Map<String, dynamic>?> savePersonalRecord({required int movementId, required String value, required String date}) =>
      _call('POST', ['save_pr'], body: {'movement_id': movementId, 'record_value': value, 'recorded_date': date});

  static Future<Map<String, dynamic>?> deletePersonalRecord(int id) => _call('POST', ['delete_pr'], body: {'id': id});

  static Future<List<dynamic>> getChallenges() => _list(['get_challenges'], 'challenges', cacheKey: 'challenges');

  static Future<Map<String, dynamic>?> getChallenge(int id) async =>
      _asMap((await _object('get_challenge', query: {'id': '$id'}, cacheKey: 'challenge_$id'))?['challenge']);

  /// Joins the challenge / updates my score. Returns the refreshed challenge, or null.
  static Future<Map<String, dynamic>?> saveChallengeEntry({required int challengeId, required String score, String notes = ''}) async =>
      _asMap((await _call('POST', ['save_challenge_entry'], body: {'challenge_id': challengeId, 'score': score, 'notes': notes}))?['challenge']);

  static Future<bool> deleteChallengeEntry(int challengeId) async =>
      await _call('POST', ['delete_challenge_entry'], body: {'challenge_id': challengeId}) != null;

  static Future<bool> saveChallenge({
    int? id,
    required String title,
    required String description,
    required String scoreType,
    required String startDate,
    required String endDate,
  }) async =>
      await _call('POST', ['save_challenge'], body: {
        'id': ?id,
        'title': title,
        'description': description,
        'score_type': scoreType,
        'start_date': startDate,
        'end_date': endDate,
      }) !=
      null;

  static Future<bool> deleteChallenge(int id) async => await _call('POST', ['delete_challenge'], body: {'id': id}) != null;

  /// Consecutive weeks with at least one booked session.
  static Future<WeekStreak?> getStreak() async {
    final s = _asMap((await _object('get_streak', cacheKey: 'streak'))?['streak']);
    return s == null ? null : WeekStreak.fromJson(s);
  }

  static Future<bool> postAnnouncement(String title, String message) async =>
      await _call('POST', ['post_announcement'], body: {'title': title, 'message': message}) != null;

  /// Class schedule. Coaches receive only the classes assigned to them.
  static Future<List<dynamic>> getClasses() => _list(['get_classes', 'schedule'], 'classes', cacheKey: 'classes');

  /// The signed-in member's bookings.
  static Future<List<dynamic>> getUserBookings() => _list(['get_user_bookings', 'my_bookings'], 'bookings', cacheKey: 'my_bookings');

  /// Admin: every booking. Coach: bookings for their own classes.
  static Future<List<dynamic>> getAllBookings() => _list(['get_all_bookings'], 'bookings');

  /// Books a class for the signed-in member. Returns false (see [lastError]) on failure.
  static Future<bool> bookClass(String classId) async =>
      await _call('POST', ['book_class', 'book'], body: {'class_id': int.tryParse(classId) ?? classId}) != null;

  /// Permanently deletes the signed-in member's account (App Store / Google Play requirement).
  static Future<bool> deleteMyAccount(String password) async =>
      await _call('POST', ['delete_my_account'], body: {'password': password}) != null;

  static Future<bool> cancelBooking(int bookingId) async => await _call('POST', ['cancel_booking'], body: {'booking_id': bookingId}) != null;

  static Future<List<dynamic>> getAnnouncements() => _list(['get_announcements', 'announcements'], 'announcements', cacheKey: 'announcements');

  static Future<List<dynamic>> getBirthdays() => _list(['get_birthdays', 'upcoming_birthdays'], 'birthdays', cacheKey: 'birthdays');

  // ------------------------------------------------------------ activity sync

  /// Uploads one day's compact summary (steps + water). Detailed history stays on the device.
  static Future<bool> saveDailyActivity(DailyActivity d) async =>
      await _call('POST', ['save_health_metrics', 'health_metrics'], body: {
        'record_date': d.day,
        'steps': d.steps,
        'step_goal': d.stepGoal,
        'water_glasses': d.water,
        'water_goal': d.waterGoal,
      }) !=
      null;

  /// Daily summaries stored on the server (used to restore history on a new phone).
  static Future<List<DailyActivity>> getActivityHistory() async {
    final data = await _call('GET', ['get_health_metrics', 'health_metrics']);
    final list = data?['metrics'] is List ? data!['metrics'] as List : const [];
    int n(dynamic v, int fallback) => int.tryParse('${v ?? ''}') ?? (v is num ? v.toInt() : fallback);
    return [
      for (final m in list.whereType<Map>())
        if (DateTime.tryParse('${m['record_date']}') != null)
          DailyActivity(
            day: '${m['record_date']}'.substring(0, 10),
            steps: n(m['steps'], 0),
            stepGoal: n(m['step_goal'], 10000),
            water: n(m['water_glasses'], 0),
            waterGoal: n(m['water_goal'], 8),
          ),
    ];
  }
}

/// MTN MoMo Pay details for paying the gym.
/// A membership plan the member can pay for (Premium, Punch Card, PT…).
class MembershipPlan {
  final int id;
  final String name;
  final String summary;
  final String priceLabel;

  const MembershipPlan({required this.id, required this.name, this.summary = '', this.priceLabel = ''});

  factory MembershipPlan.fromJson(Map<String, dynamic> j) => MembershipPlan(
        id: int.tryParse('${j['id']}') ?? 0,
        name: '${j['name'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        priceLabel: '${j['price_label'] ?? ''}',
      );
}

class MomoInfo {
  /// MTN Rwanda MoMo Pay menu; the member then enters the gym's merchant code.
  static const defaultUssd = '*182*8*1#';
  static const defaultMerchantCode = '082381';

  final String merchantCode;
  final String merchantName;
  final String ussd;
  final String price;

  /// The member's CF1KHills number (e.g. CF1K-1002), used as their payment code.
  final String paymentCode;
  final List<MembershipPlan> plans;

  const MomoInfo({
    this.merchantCode = defaultMerchantCode,
    this.merchantName = 'CrossFit 1000 Hills',
    this.ussd = defaultUssd,
    this.price = '',
    this.paymentCode = '',
    this.plans = const [],
  });

  factory MomoInfo.fromJson(Map<String, dynamic> j) {
    final code = '${j['merchant_code'] ?? defaultMerchantCode}'.replaceAll(RegExp(r'[^0-9]'), '');
    final ussd = '${j['ussd'] ?? ''}'.trim();
    final name = '${j['merchant_name'] ?? ''}'.trim();
    return MomoInfo(
      merchantCode: code,
      merchantName: name.isEmpty ? 'CrossFit 1000 Hills' : name,
      // Only digits, * and # may be dialled.
      ussd: RegExp(r'^[0-9*#]{3,40}$').hasMatch(ussd) ? ussd : defaultUssd,
      price: '${j['price'] ?? ''}'.trim(),
      paymentCode: '${j['payment_code'] ?? ''}'.trim(),
      plans: [
        for (final p in (j['plans'] is List ? j['plans'] as List : const []))
          if (p is Map) MembershipPlan.fromJson(Map<String, dynamic>.from(p)),
      ].where((p) => p.id > 0).toList(),
    );
  }

  /// Picks the transaction ID out of a pasted MoMo SMS (or returns the text if it already
  /// looks like an ID). Returns '' if nothing usable is found.
  static String extractReference(String text) {
    final t = text.trim();
    if (t.isEmpty) return '';
    if (RegExp(r'^[A-Za-z0-9]{6,30}$').hasMatch(t)) return t;
    // "Financial Transaction Id: 12345678901", "Ref: AB12CD34", "TxId 123456789" ...
    // Most specific label first, so a "Merchant ID" in the same SMS isn't picked.
    for (final label in [r'transaction\s*id|txn\s*id|txid', r'ref(?:erence)?(?:\s*(?:no|number))?', r'(?<!merchant\s)id']) {
      for (final m in RegExp('\\b(?:$label)\\s*[:.#]?\\s*([A-Za-z0-9]{6,30})\\b', caseSensitive: false).allMatches(t)) {
        final id = m.group(1)!;
        if (RegExp(r'\d').hasMatch(id)) return id;
      }
    }
    // Otherwise the longest run of 8+ digits that isn't a phone number or an amount.
    final runs = RegExp(r'(?<![\d+])\d{8,20}(?!\d)').allMatches(t).map((m) => m.group(0)!).where((d) => !d.startsWith('2507') && !d.startsWith('07')).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return runs.isEmpty ? '' : runs.first;
  }
}

class _Reply {
  final int status;
  final Map<String, dynamic>? data;
  final bool network;

  const _Reply(this.status, this.data) : network = false;
  const _Reply.network()
      : status = 0,
        data = null,
        network = true;

  String get message => (data?['message'] ?? '').toString();
}
