import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'repo.dart';

enum Role { patient, doctor, admin }

/// Tracks who is logged in and what they may see. Drives router redirects.
class AppSession extends ChangeNotifier {
  AppSession() {
    _sub = sb.auth.onAuthStateChange.listen((_) => reload());
    reload();
  }

  late final StreamSubscription<AuthState> _sub;

  bool loading = true;
  Role? role;
  String? doctorStatus; // null = no doctor profile yet; PENDING / APPROVED / REJECTED

  /// Set on the landing page before OTP so a new number goes to doctor registration.
  bool wantsDoctor = false;
  /// Category selected from the public marketplace before authentication.
  String? requestedCategorySlug;

  bool get loggedIn => sb.auth.currentSession != null;

  Future<void> reload() async {
    if (!loggedIn) {
      loading = false;
      role = null;
      doctorStatus = null;
      notifyListeners();
      return;
    }
    loading = true;
    notifyListeners();
    try {
      final p = await sb.from('profiles').select('role').eq('id', Repo.uid).maybeSingle();
      role = switch (p?['role']) {
        'ADMIN' => Role.admin,
        'DOCTOR' => Role.doctor,
        _ => Role.patient,
      };
      doctorStatus = null;
      if (role == Role.doctor) {
        final d = await sb
            .from('doctor_profiles')
            .select('verification_status')
            .eq('user_id', Repo.uid)
            .maybeSingle();
        doctorStatus = d == null ? null : d['verification_status'] as String?;
      }
    } catch (_) {
      role = Role.patient;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> signOut() async {
    wantsDoctor = false;
    requestedCategorySlug = null;
    await sb.auth.signOut();
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// Makes the [AppSession] available to any widget: `SessionScope.of(context)`.
class SessionScope extends InheritedNotifier<AppSession> {
  const SessionScope({super.key, required AppSession session, required super.child}) : super(notifier: session);

  static AppSession of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SessionScope>()!.notifier!;
}
