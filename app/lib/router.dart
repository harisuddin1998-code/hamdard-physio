import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'data/session.dart';
import 'features/admin/admin_shell.dart';
import 'features/auth/landing_screen.dart';
import 'features/auth/marketplace_landing_screen.dart';
import 'features/auth/otp_screen.dart';
import 'features/auth/phone_screen.dart';
import 'features/auth/staff_login_screen.dart';
import 'features/doctor/doctor_appointment_screen.dart';
import 'features/doctor/doctor_register_screen.dart';
import 'features/doctor/doctor_settings_screen.dart';
import 'features/doctor/doctor_shell.dart';
import 'features/doctor/doctor_status_screen.dart';
import 'features/doctor/linked_patients_screen.dart';
import 'features/doctor/topup_screen.dart';
import 'features/patient/new_post_screen.dart';
import 'features/patient/patient_appointment_screen.dart';
import 'features/patient/patient_home.dart';

const _public = {'/', '/login', '/otp', '/staff'};

/// While the signed-in user's role is first being loaded we show a splash screen; this is the page they asked
/// for (e.g. /patient/appt/12 after a page reload), restored afterwards. The role check still applies to it.
String? _resumeAt;

/// Client-side routing guard. Real enforcement is server-side (RLS + role checks in every RPC).
GoRouter buildRouter(AppSession s) => GoRouter(
      initialLocation: '/',
      refreshListenable: s,
      redirect: (context, state) {
        final loc = state.matchedLocation;
        // Links from the website: /start/patient or /start/doctor → the login for that role
        // (signed-in users just continue to their own home).
        if (loc.startsWith('/start/')) {
          if (s.loggedIn && (s.loading || s.role == null)) {
            _resumeAt = state.uri.toString();
            return '/splash';
          }
          s.wantsDoctor = loc == '/start/doctor';
          s.requestedCategorySlug = state.uri.queryParameters['categorySlug'];
          if (!s.loggedIn) return '/login';
          if (!s.wantsDoctor && s.role == Role.doctor) return '/switch/patient';
          return '/';
        }
        if (!s.loggedIn) {
          _resumeAt = null;
          return _public.contains(loc) ? null : '/';
        }
        // Splash only until the role is known. Later reloads (token refresh, "Check status") keep the page.
        if (s.loading && s.role == null) {
          if (loc != '/splash' && !_public.contains(loc)) _resumeAt = state.uri.toString();
          return loc == '/splash' ? null : '/splash';
        }
        // Kept until the user moves on: a session refresh can re-check "/splash" after we already left it.
        if (loc == '/splash' && _resumeAt != null) return _resumeAt; // role rules below apply on the next pass
        if (loc != '/splash' && state.uri.toString() != _resumeAt) _resumeAt = null;

        if (loc == '/switch/patient' && s.role == Role.doctor) return null;

        final approvedDoctor = s.role == Role.doctor && s.doctorStatus == 'APPROVED';
        final home = switch (s.role) {
          Role.admin => '/admin',
          Role.doctor => approvedDoctor ? '/doctor' : '/doctor/status',
          _ => s.wantsDoctor
              ? '/doctor/register'
              : (s.requestedCategorySlug == null ? '/patient' : '/patient/new?categorySlug=${Uri.encodeComponent(s.requestedCategorySlug!)}'),
        };
        final allowed = switch (s.role) {
          Role.admin => loc.startsWith('/admin'),
          Role.doctor => approvedDoctor
              ? loc.startsWith('/doctor') && loc != '/doctor/status' && loc != '/doctor/register'
              : loc == '/doctor/status' || loc == '/doctor/register',
          _ => loc.startsWith('/patient') || loc == '/doctor/register',
        };
        return allowed ? null : home;
      },
      routes: [
        GoRoute(path: '/', builder: (_, __) => const MarketplaceLandingScreen()),
        GoRoute(path: '/start/:role', builder: (_, __) => const SizedBox.shrink()),
        GoRoute(path: '/switch/patient', builder: (_, __) => const _PatientAccountSwitch()),
        GoRoute(path: '/login', builder: (_, __) => const PhoneScreen()),
        GoRoute(path: '/otp', builder: (_, st) => OtpScreen(phone: st.uri.queryParameters['phone'] ?? '')),
        GoRoute(path: '/staff', builder: (_, __) => const StaffLoginScreen()),
        GoRoute(
          path: '/splash',
          builder: (_, __) => const Scaffold(body: Center(child: CircularProgressIndicator())),
        ),
        // Patient
        GoRoute(path: '/patient', builder: (_, __) => const PatientHome()),
        GoRoute(path: '/patient/new', builder: (_, st) => NewPostScreen(initialTag: st.uri.queryParameters['tag'], initialCategoryId: int.tryParse(st.uri.queryParameters['category'] ?? ''), initialCategorySlug: st.uri.queryParameters['categorySlug'])),
        GoRoute(
          path: '/patient/appt/:id',
          builder: (_, st) => PatientAppointmentScreen(id: int.parse(st.pathParameters['id']!)),
        ),
        // Doctor
        GoRoute(path: '/doctor/register', builder: (_, __) => const DoctorRegisterScreen()),
        GoRoute(path: '/doctor/status', builder: (_, __) => const DoctorStatusScreen()),
        GoRoute(path: '/doctor', builder: (_, __) => const DoctorShell()),
        GoRoute(
          path: '/doctor/appt/:id',
          builder: (_, st) => DoctorAppointmentScreen(id: int.parse(st.pathParameters['id']!)),
        ),
        GoRoute(path: '/doctor/topup', builder: (_, __) => const TopupScreen()),
        GoRoute(path: '/doctor/settings', builder: (_, __) => const DoctorSettingsScreen()),
        GoRoute(path: '/doctor/patients', builder: (_, __) => const LinkedPatientsScreen()),
        // Admin / Ops
        GoRoute(path: '/admin', builder: (_, __) => const AdminShell()),
      ],
    );

class _PatientAccountSwitch extends StatelessWidget {
  const _PatientAccountSwitch();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Patient booking')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.switch_account_rounded, size: 64),
                const SizedBox(height: 20),
                const Text('This phone number is registered as a physiotherapist.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                const Text('To book a home visit, sign out and continue with a different phone number registered as a patient.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 24),
                FilledButton.icon(
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Sign out and continue'),
                  onPressed: () async {
                    final session = SessionScope.of(context);
                    session.wantsDoctor = false;
                    await session.signOut();
                    if (context.mounted) context.go('/login');
                  },
                ),
                TextButton(onPressed: () => context.go('/doctor'), child: const Text('Back to physio portal')),
              ]),
            ),
          ),
        ),
      );
}
