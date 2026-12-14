import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';

SupabaseClient get sb => Supabase.instance.client;

/// Thin wrapper over the backend RPCs (see supabase/migrations/*_functions.sql).
/// All writes go through RPCs; direct table reads rely on RLS.
class Repo {
  static String get uid => sb.auth.currentUser!.id;

  /// Live updates for rows of [table] where [column] = current user (RLS-filtered by Supabase Realtime).
  /// Dispose with `sb.removeChannel(channel)`.
  static RealtimeChannel watch(String table, String column, void Function() onChange) => sb
      .channel('$table-$uid-${DateTime.now().microsecondsSinceEpoch}')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: column, value: uid),
        callback: (_) => onChange(),
      )
      .subscribe();

  // ───────── Reference data ─────────
  static List<City>? _cities;
  static List<Area>? _areas;

  static Future<List<City>> cities() async =>
      _cities ??= (await sb.from('cities').select().order('name', ascending: true)).map(City.fromJson).toList();

  static Future<List<Area>> areas(int cityId) async {
    _areas ??= (await sb.from('areas').select().order('name', ascending: true)).map(Area.fromJson).toList();
    return _areas!.where((a) => a.cityId == cityId).toList();
  }

  // ───────── Storage (private buckets, files under "<uid>/") ─────────
  static Future<String> upload(String bucket, String label, Uint8List bytes, String ext) async {
    final e = ext.toLowerCase();
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}_$label.$e';
    final type = switch (e) {
      'pdf' => 'application/pdf',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    await sb.storage.from(bucket).uploadBinary(path, bytes, fileOptions: FileOptions(contentType: type));
    return path;
  }

  static Future<String> signedUrl(String bucket, String path) =>
      sb.storage.from(bucket).createSignedUrl(path, 600);

  static Future<void> auditAdminAction(String action, {String? targetType, String? targetId, Map<String, dynamic>? metadata}) =>
      sb.rpc('audit_admin_action', params: {
        'p_action': action,
        'p_target_type': targetType,
        'p_target_id': targetId,
        'p_metadata': metadata ?? <String, dynamic>{},
      });

  static Future<int> requestAccountDeletion([String? reason]) async {
    final value = await sb.rpc('request_account_deletion', params: {'p_reason': reason});
    return (value as num).toInt();
  }

  static Future<List<dynamic>> adminDeletionQueue() async {
    final value = await sb.rpc('admin_deletion_queue');
    return (value as List<dynamic>);
  }

  static Future<void> adminProcessDeletion(int requestId, String decision, {String? note, String? retentionReason}) =>
      sb.rpc('admin_process_deletion', params: {
        'p_request_id': requestId,
        'p_decision': decision,
        'p_note': note,
        'p_retention_reason': retentionReason,
      });

  // ───────── Patient ─────────
  static Future<int> createPost({
    required String name,
    required int cityId,
    int? areaId,
    double? lat,
    double? lng,
    String? address,
    required String condition,
    String? conditionTag,
    required String slot,
    DateTime? preferredDate,
    required int offeredRate,
    String? gender,
    String? cnicNumber,
    String? cnicPath,
    String? medicalHistory,
  }) async =>
      await sb.rpc('create_post', params: {
        'p_patient_name': name,
        'p_city_id': cityId,
        'p_area_id': areaId,
        'p_lat': lat,
        'p_lng': lng,
        'p_address_note': address,
        'p_condition_text': condition,
        'p_condition_tag': conditionTag,
        'p_preferred_slot': slot,
        'p_preferred_date': preferredDate?.toIso8601String().substring(0, 10),
        'p_offered_rate': offeredRate,
        'p_gender': gender,
        'p_cnic_number': cnicNumber,
        'p_cnic_path': cnicPath,
        'p_medical_history': medicalHistory,
      }) as int;

  /// Gender and last 4 digits of the CNIC the patient already gave (null if none yet).
  static Future<Map<String, dynamic>?> myIdentity() async {
    final r = await sb.rpc('my_identity');
    return r == null ? null : Map<String, dynamic>.from(r as Map);
  }

  static Future<List<Map<String, dynamic>>> myPosts() => sb
      .from('patient_posts')
      .select('id, status, condition_text, offered_rate, preferred_slot, created_at, expires_at, areas(name)')
      .eq('patient_id', uid)
      .order('created_at', ascending: false)
      .limit(20);

  static Future<void> cancelPost(int id) => sb.rpc('cancel_post', params: {'p_post_id': id});

  static Future<List<Appt>> patientAppointments() async =>
      ((await sb.rpc('patient_appointments')) as List).map((e) => Appt(Map<String, dynamic>.from(e))).toList();

  static Future<String> respondAlert(int alertId, String response, {String? reason, String? description}) async =>
      await sb.rpc('respond_alert', params: {
        'p_alert_id': alertId,
        'p_response': response,
        'p_reason': reason,
        'p_description': description,
      }) as String;

  // ───────── Doctor ─────────
  static Future<Map<String, dynamic>?> myDoctorProfile() =>
      sb.from('doctor_profiles').select('*, doctor_areas(area_id)').eq('user_id', uid).maybeSingle();

  static Future<void> registerDoctor(Map<String, dynamic> params) => sb.rpc('register_doctor', params: params);

  static Future<void> setProfessionalCategory(int categoryId, {String? specialization}) =>
      sb.rpc('set_professional_category', params: {
        'p_category_id': categoryId,
        'p_specialization': specialization,
      });

  static Future<void> updateDoctorSettings({
    required int cityId,
    required List<int> areaIds,
    required int radiusKm,
    double? baseLat,
    double? baseLng,
    required bool accepting,
  }) =>
      sb.rpc('update_doctor_settings', params: {
        'p_city_id': cityId,
        'p_area_ids': areaIds,
        'p_travel_radius_km': radiusKm,
        'p_base_lat': baseLat,
        'p_base_lng': baseLng,
        'p_is_accepting_leads': accepting,
      });

  static Future<List<Lead>> leadFeed() async =>
      ((await sb.rpc('get_lead_feed')) as List).map((e) => Lead(Map<String, dynamic>.from(e))).toList();

  static Future<int> acceptLead(int postId) async =>
      await sb.rpc('accept_lead', params: {'p_post_id': postId}) as int;

  static Future<List<Appt>> doctorAppointments() async =>
      ((await sb.rpc('doctor_appointments')) as List).map((e) => Appt(Map<String, dynamic>.from(e))).toList();

  static Future<void> submitDetails(int apptId, DateTime at, int rate, String? notes) =>
      sb.rpc('submit_appointment_details', params: {
        'p_appointment_id': apptId,
        'p_scheduled_at': at.toUtc().toIso8601String(),
        'p_agreed_rate': rate,
        'p_notes': notes,
      });

  static Future<void> endSession(int apptId) => sb.rpc('end_session', params: {'p_appointment_id': apptId});

  static Future<void> cancelAppointment(int apptId, String reason) =>
      sb.rpc('doctor_cancel_appointment', params: {'p_appointment_id': apptId, 'p_reason': reason});

  static Future<void> reportFakeLead(int apptId, String description) =>
      sb.rpc('report_fake_lead', params: {'p_appointment_id': apptId, 'p_description': description});

  static Future<List<Map<String, dynamic>>> linkedPatients() async =>
      List<Map<String, dynamic>>.from((await sb.rpc('doctor_linked_patients')) as List);

  static Future<int> bookRepeat(String patientId, DateTime at, int rate, String? notes) async =>
      await sb.rpc('book_repeat_session', params: {
        'p_patient_id': patientId,
        'p_scheduled_at': at.toUtc().toIso8601String(),
        'p_agreed_rate': rate,
        'p_notes': notes,
      }) as int;

  static Future<Wallet> wallet() async =>
      Wallet.fromJson(await sb.from('wallets').select().eq('doctor_id', uid).maybeSingle());

  static Future<List<Map<String, dynamic>>> ledger() => sb
      .from('wallet_transactions')
      .select()
      .order('created_at', ascending: false)
      .limit(100);

  static Future<List<Map<String, dynamic>>> myTopups() =>
      sb.from('topup_requests').select().eq('doctor_id', uid).order('created_at', ascending: false).limit(20);

  static Future<List<Map<String, dynamic>>> professionalCategories() async =>
      List<Map<String, dynamic>>.from(await sb.from('professional_categories').select().eq('is_enabled', true).order('name'));

  static Future<List<Map<String, dynamic>>> registrationCategories() async =>
      List<Map<String, dynamic>>.from(await sb.rpc('registration_categories'));

  static Future<List<Map<String, dynamic>>> serviceCatalogue(int categoryId) async =>
      List<Map<String, dynamic>>.from(await sb.from('service_catalogue').select().eq('category_id', categoryId).eq('is_enabled', true).order('name'));

  static Future<int> createSpecialtyPost({
    required String patientName,
    required int categoryId,
    required int serviceId,
    required String appointmentType,
    required String consultationMode,
    required int cityId,
    int? areaId,
    double? lat,
    double? lng,
    required String address,
    required String condition,
    String? conditionTag,
    required String preferredSlot,
    DateTime? preferredDate,
    required int offeredRate,
    bool familyMemberConsent = false,
    required bool emergencyScreened,
    String? gender,
    String? cnicNumber,
    String? cnicPath,
    String? medicalHistory,
  }) async {
    final value = await sb.rpc('create_specialty_post', params: {
      'p_patient_name': patientName,
      'p_category_id': categoryId,
      'p_service_id': serviceId,
      'p_appointment_type': appointmentType,
      'p_consultation_mode': consultationMode,
      'p_city_id': cityId,
      'p_area_id': areaId,
      'p_lat': lat,
      'p_lng': lng,
      'p_address_note': address,
      'p_condition_text': condition,
      'p_condition_tag': conditionTag,
      'p_preferred_slot': preferredSlot,
      'p_preferred_date': preferredDate?.toIso8601String().substring(0, 10),
      'p_offered_rate': offeredRate,
      'p_family_member_consent': familyMemberConsent,
      'p_emergency_screened': emergencyScreened,
      'p_gender': gender,
      'p_cnic_number': cnicNumber,
      'p_cnic_path': cnicPath,
      'p_medical_history': medicalHistory,
    });
    return (value as num).toInt();
  }

  static Future<void> requestTopup(int amount, String method, String sender, String ref, String screenshotPath) =>
      sb.rpc('request_topup', params: {
        'p_amount': amount,
        'p_method': method,
        'p_sender_account': sender,
        'p_txn_reference': ref,
        'p_screenshot_path': screenshotPath,
      });

  // ───────── Admin ─────────
  static Future<Map<String, dynamic>> adminStats() async =>
      Map<String, dynamic>.from(await sb.rpc('admin_stats') as Map);

  static Future<List<Map<String, dynamic>>> doctorQueue([String status = 'PENDING']) async =>
      List<Map<String, dynamic>>.from((await sb.rpc('admin_doctor_queue', params: {'p_status': status})) as List);

  static Future<void> reviewDoctor(String id, bool approve, [String? reason]) =>
      sb.rpc('admin_review_doctor', params: {'p_doctor_id': id, 'p_approve': approve, 'p_reason': reason});

  static Future<List<Map<String, dynamic>>> credentialQueue() async =>
      List<Map<String, dynamic>>.from((await sb.rpc('admin_credential_queue')) as List);

  static Future<List<Map<String, dynamic>>> credentialChecklist(int id) async =>
      List<Map<String, dynamic>>.from((await sb.rpc('admin_credential_checklist', params: {'p_credential_id': id})) as List);

  static Future<void> reviewProfessionalCredential(int id, String status, String notes, {Map<String, dynamic>? evidence, String? additionalDocuments}) =>
      sb.rpc('admin_review_professional_credential', params: {
        'p_credential_id': id,
        'p_status': status,
        'p_notes': notes,
        'p_evidence': evidence ?? <String, dynamic>{},
        'p_additional_documents': additionalDocuments,
      });

  static Future<List<Map<String, dynamic>>> topupQueue([String status = 'PENDING']) async =>
      List<Map<String, dynamic>>.from((await sb.rpc('admin_topup_queue', params: {'p_status': status})) as List);

  static Future<void> reviewTopup(int id, bool approve, [String? reason]) =>
      sb.rpc('admin_review_topup', params: {'p_topup_id': id, 'p_approve': approve, 'p_reason': reason});

  static Future<List<Appt>> adminAppointments(List<String> statuses) async =>
      ((await sb.rpc('admin_appointments', params: {'p_statuses': statuses})) as List)
          .map((e) => Appt(Map<String, dynamic>.from(e)))
          .toList();

  static Future<List<Appt>> flaggedAppointments() async =>
      ((await sb.rpc('admin_flagged_appointments')) as List).map((e) => Appt(Map<String, dynamic>.from(e))).toList();

  static Future<void> confirmCall(int apptId, {DateTime? at, int? rate, String? note}) =>
      sb.rpc('admin_confirm_call', params: {
        'p_appointment_id': apptId,
        'p_scheduled_at': at?.toUtc().toIso8601String(),
        'p_agreed_rate': rate,
        'p_note': note,
      });

  static Future<void> settle(int apptId, String note) =>
      sb.rpc('admin_settle_appointment', params: {'p_appointment_id': apptId, 'p_note': note});

  static Future<void> refund(int apptId, String note) =>
      sb.rpc('admin_refund_appointment', params: {'p_appointment_id': apptId, 'p_note': note});

  static Future<void> resolveDispute(int disputeId, String resolution, String notes) =>
      sb.rpc('admin_resolve_dispute', params: {'p_dispute_id': disputeId, 'p_resolution': resolution, 'p_notes': notes});

  static Future<void> resolveFlag(int flagId, String note) =>
      sb.rpc('admin_resolve_flag', params: {'p_flag_id': flagId, 'p_note': note});
}
