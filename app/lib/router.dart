import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'data/session.dart';
import 'features/admin/admin_shell.dart';
import 'features/auth/landing_screen.dart';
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

/// Client-side routing guard. Real enforcement is server-side (RLS + role checks in every RPC).
GoRouter buildRouter(AppSession s) => GoRouter(
      initialLocation: '/',
      refreshListenable: s,
      redirect: (context, state) {
        final loc = state.matchedLocation;
        if (!s.loggedIn) return _public.contains(loc) ? null : '/';
        if (s.loading) return loc == '/splash' ? null : '/splash';

        final approvedDoctor = s.role == Role.doctor && s.doctorStatus == 'APPROVED';
        final home = switch (s.role) {
          Role.admin => '/admin',
          Role.doctor => approvedDoctor ? '/doctor' : '/doctor/status',
          _ => s.wantsDoctor ? '/doctor/register' : '/patient',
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
        GoRoute(path: '/', builder: (_, __) => const LandingScreen()),
        GoRoute(path: '/login', builder: (_, __) => const PhoneScreen()),
        GoRoute(path: '/otp', builder: (_, st) => OtpScreen(phone: st.uri.queryParameters['phone'] ?? '')),
        GoRoute(path: '/staff', builder: (_, __) => const StaffLoginScreen()),
        GoRoute(
          path: '/splash',
          builder: (_, __) => const Scaffold(body: Center(child: CircularProgressIndicator())),
        ),
        // Patient
        GoRoute(path: '/patient', builder: (_, __) => const PatientHome()),
        GoRoute(path: '/patient/new', builder: (_, st) => NewPostScreen(initialTag: st.uri.queryParameters['tag'])),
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
