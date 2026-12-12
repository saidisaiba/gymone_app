/// A gym account (member, coach or admin) as returned by the API.
///
/// The server has used several shapes over time, so parsing is tolerant:
///  * numbers may arrive as strings ("1") because PDO returns strings;
///  * membership data may be flat (`is_active`, `expiry_date`) or nested in
///    `subscription`;
///  * members may have role `client`, `user` or `member`.
class UserModel {
  final int id;
  final String name;
  final String email;

  /// Normalised role: `client`, `coach` or `admin`.
  final String role;

  /// The role exactly as the server stores it (used when sending updates back).
  final String serverRole;
  final String phoneNumber;
  final String memberNumber;
  final String birthdate;
  final String profileImage;
  final bool isActive;
  final String expiryDate;
  final String membershipType;

  /// First sign-in: the member must update phone, birthdate and password before using the app.
  final bool needsProfileSetup;

  /// Plan details from the server (sessions left, paused…). Null on older servers.
  final MembershipStatus? membership;

  /// The member's own payment code (e.g. CF0042), shown when paying with MoMo.
  final String paymentCode;

  /// Birthday without the year ("--05-14" from the server) or with it ("1990-05-14").
  bool get birthdayHasYear => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(birthdate);

  UserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    String? serverRole,
    this.phoneNumber = '',
    this.memberNumber = '',
    this.birthdate = '',
    this.profileImage = '',
    this.isActive = false,
    this.expiryDate = 'N/A',
    this.membershipType = '',
    this.needsProfileSetup = false,
    this.membership,
    String paymentCode = '',
  })  : serverRole = serverRole ?? role,
        // The payment code is the member's CF1KHills number, assigned automatically by the server.
        paymentCode = paymentCode.isNotEmpty ? paymentCode : memberNumber;

  bool get isAdmin => role == 'admin';
  bool get isCoach => role == 'coach';
  bool get isMember => role == 'client';

  static const memberRoleNames = {'client', 'user', 'member'};

  static String normaliseRole(String raw) {
    final r = raw.toLowerCase().trim();
    if (r == 'admin' || r == 'coach') return r;
    return 'client';
  }

  static String _str(dynamic v) => v == null ? '' : v.toString();

  static bool _truthy(dynamic v) => v == true || v == 1 || v == '1' || v == 'true';

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final sub = json['subscription'] is Map ? Map<String, dynamic>.from(json['subscription']) : const <String, dynamic>{};
    dynamic pick(String key) => json[key] ?? sub[key];

    final expiry = _str(pick('expiry_date'));
    // The server's is_active already includes sessions left and pauses.
    var active = _truthy(json['is_active'] ?? sub['is_active']);
    // A flag left at 1 after the expiry date has passed is not an active membership.
    final parsedExpiry = DateTime.tryParse(expiry);
    if (active && parsedExpiry != null) {
      final today = DateTime.now();
      active = !parsedExpiry.isBefore(DateTime(today.year, today.month, today.day));
    }

    final rawRole = _str(json['role']).isEmpty ? 'client' : _str(json['role']);
    return UserModel(
      id: int.tryParse(_str(json['id'])) ?? 0,
      name: _str(json['name']),
      email: _str(json['email']),
      role: normaliseRole(rawRole),
      serverRole: rawRole,
      phoneNumber: _str(json['phone_number']),
      memberNumber: _str(json['member_number']),
      birthdate: _str(json['birthdate']),
      profileImage: _str(json['profile_image'] ?? json['profile_picture'] ?? json['avatar']),
      isActive: active,
      expiryDate: expiry.isEmpty ? 'N/A' : expiry,
      membershipType: _str(pick('membership_type')),
      needsProfileSetup: _truthy(json['needs_profile_setup']),
      membership: json['membership'] is Map ? MembershipStatus.fromJson(Map<String, dynamic>.from(json['membership'])) : null,
      paymentCode: _str(json['payment_code']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'role': serverRole,
        'phone_number': phoneNumber,
        'member_number': memberNumber,
        'birthdate': birthdate,
        'profile_image': profileImage,
        'is_active': isActive ? 1 : 0,
        'expiry_date': expiryDate,
        'membership_type': membershipType,
        'needs_profile_setup': needsProfileSetup,
        if (membership != null) 'membership': membership!.toJson(),
        'payment_code': paymentCode,
      };

  UserModel copyWith({bool? isActive, String? expiryDate}) => UserModel(
        id: id,
        name: name,
        email: email,
        role: role,
        serverRole: serverRole,
        phoneNumber: phoneNumber,
        memberNumber: memberNumber,
        birthdate: birthdate,
        profileImage: profileImage,
        isActive: isActive ?? this.isActive,
        expiryDate: expiryDate ?? this.expiryDate,
        membershipType: membershipType,
        needsProfileSetup: needsProfileSetup,
        membership: membership,
        paymentCode: paymentCode,
      );
}

/// A member's current plan as the server tracks it.
/// status: none | active | frozen (paused) | expired | used_up (no sessions left) | inactive
class MembershipStatus {
  final String status;
  final String plan;
  final String summary;
  final String expiryDate;
  final int? sessionsTotal;
  final int? sessionsUsed;
  final int? sessionsLeft;
  final bool countsBookings;
  final bool frozen;
  final String frozenSince;

  const MembershipStatus({
    this.status = 'none',
    this.plan = '',
    this.summary = '',
    this.expiryDate = '',
    this.sessionsTotal,
    this.sessionsUsed,
    this.sessionsLeft,
    this.countsBookings = true,
    this.frozen = false,
    this.frozenSince = '',
  });

  bool get active => status == 'active';
  bool get isSessionPlan => sessionsTotal != null;

  static int? _int(dynamic v) => v == null ? null : int.tryParse('$v');

  factory MembershipStatus.fromJson(Map<String, dynamic> j) => MembershipStatus(
        status: '${j['status'] ?? 'none'}',
        plan: '${j['plan'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        expiryDate: '${j['expiry_date'] ?? ''}',
        sessionsTotal: _int(j['sessions_total']),
        sessionsUsed: _int(j['sessions_used']),
        sessionsLeft: _int(j['sessions_left']),
        countsBookings: j['counts_bookings'] != false && j['counts_bookings'] != 0,
        frozen: j['frozen'] == true || j['frozen'] == 1,
        frozenSince: '${j['frozen_since'] ?? ''}',
      );

  Map<String, dynamic> toJson() => {
        'status': status,
        'plan': plan,
        'summary': summary,
        'expiry_date': expiryDate,
        'sessions_total': sessionsTotal,
        'sessions_used': sessionsUsed,
        'sessions_left': sessionsLeft,
        'counts_bookings': countsBookings,
        'frozen': frozen,
        'frozen_since': frozenSince,
      };
}
