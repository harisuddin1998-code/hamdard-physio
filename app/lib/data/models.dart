import '../core/format.dart';

Map<String, dynamic> _map(dynamic v) => v == null ? {} : Map<String, dynamic>.from(v as Map);
double? _d(dynamic v) => (v as num?)?.toDouble();

class City {
  City(this.id, this.name);
  final int id;
  final String name;
  factory City.fromJson(Map<String, dynamic> j) => City(j['id'] as int, j['name'] as String);
}

class Area {
  Area(this.id, this.cityId, this.name, this.lat, this.lng);
  final int id, cityId;
  final String name;
  final double lat, lng;
  factory Area.fromJson(Map<String, dynamic> j) =>
      Area(j['id'] as int, j['city_id'] as int, j['name'] as String, _d(j['lat'])!, _d(j['lng'])!);
}

/// Mirrors internal.appointment_card() JSON. Fields are redacted per role on the server.
class Appt {
  Appt(this.raw);
  final Map<String, dynamic> raw;

  int get id => raw['id'] as int;
  String get status => raw['status'] as String;
  int? get postId => raw['post_id'] as int?;
  int get sessionNumber => (raw['session_number'] as int?) ?? 1;
  bool get isLeadSession => raw['is_lead_session'] == true;
  int get leadFee => (raw['lead_fee'] as int?) ?? 0;
  DateTime? get scheduledAt => parseDt(raw['scheduled_at']);
  int? get agreedRate => raw['agreed_rate'] as int?;
  String? get doctorNotes => raw['doctor_notes'] as String?;
  DateTime? get createdAt => parseDt(raw['created_at']);
  DateTime? get callConfirmedAt => parseDt(raw['call_confirmed_at']);
  DateTime? get arrivedAt => parseDt(raw['arrived_at']);
  DateTime? get endedAt => parseDt(raw['ended_at']);
  DateTime? get settledAt => parseDt(raw['settled_at']);
  String? get cancelReason => raw['cancel_reason'] as String?;

  Map<String, dynamic> get patient => _map(raw['patient']);
  Map<String, dynamic> get doctor => _map(raw['doctor']);
  Map<String, dynamic>? get post => raw['post'] == null ? null : _map(raw['post']);
  Map<String, dynamic>? get pendingAlert => raw['pending_alert'] == null ? null : _map(raw['pending_alert']);
  Map<String, dynamic>? get dispute => raw['dispute'] == null ? null : _map(raw['dispute']);
  List<Map<String, dynamic>> get openFlags =>
      ((raw['open_flags'] as List?) ?? []).map((e) => _map(e)).toList();

  String get patientName => (patient['name'] as String?) ?? 'Patient';
  String? get patientPhone => patient['phone'] as String?;
  String? get patientGender => patient['gender'] as String?;
  String? get medicalHistory => post?['medical_history'] as String?;
  /// CNIC details; only present when the viewer is ops.
  Map<String, dynamic>? get identity => raw['identity'] == null ? null : _map(raw['identity']);
  String get doctorName => (doctor['name'] as String?) ?? 'Physiotherapist';
  String? get doctorPhone => doctor['phone'] as String?;
  String? get condition => post?['condition_text'] as String?;
  String get location => [post?['area'], post?['city']].whereType<String>().join(', ');
  double? get lat => _d(post?['lat']);
  double? get lng => _d(post?['lng']);

  bool get isActive => const {'ACCEPTED', 'PENDING_CALL', 'CALL_CONFIRMED', 'ARRIVED', 'COMPLETED', 'DISPUTED'}
      .contains(status);
}

class Lead {
  Lead(this.raw);
  final Map<String, dynamic> raw;
  int get postId => raw['post_id'] as int;
  String get firstName => (raw['patient_first_name'] as String?) ?? 'Patient';
  String? get area => raw['area_name'] as String?;
  String get condition => raw['condition_text'] as String;
  String? get conditionTag => raw['condition_tag'] as String?;
  String? get gender => raw['patient_gender'] as String?;
  String? get medicalHistory => raw['medical_history'] as String?;
  String get slot => raw['preferred_slot'] as String;
  DateTime? get preferredDate => parseDt(raw['preferred_date']);
  int get offeredRate => raw['offered_rate'] as int;
  int get leadFee => raw['lead_fee'] as int;
  double? get distanceKm => _d(raw['distance_km']);
  DateTime? get postedAt => parseDt(raw['posted_at']);
}

class Wallet {
  Wallet(this.available, this.held);
  final int available, held;
  int get total => available + held;
  factory Wallet.fromJson(Map<String, dynamic>? j) =>
      Wallet((j?['available_balance'] as int?) ?? 0, (j?['held_balance'] as int?) ?? 0);
}
