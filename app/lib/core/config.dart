import 'package:flutter/foundation.dart' show kIsWeb;

/// Pass at build/run time:
///   flutter run --dart-define=SUPABASE_URL=https://xxx.supabase.co --dart-define=SUPABASE_ANON_KEY=eyJ...
class AppConfig {
  static const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Web builds without SUPABASE_URL talk to the server they were loaded from (app + API on one host).
  static String get supabaseUrl => _supabaseUrl.isNotEmpty ? _supabaseUrl : (kIsWeb ? Uri.base.origin : '');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  /// Audience-specific Android builds: patient, professional, or unified web app.
  static const appVariant = String.fromEnvironment('APP_VARIANT', defaultValue: 'unified');

  /// Platform's Easypaisa/JazzCash account doctors send top-ups to (shown on the top-up screen).
  static const topupAccountNo = String.fromEnvironment('TOPUP_ACCOUNT_NO');
  static const topupAccountTitle = String.fromEnvironment('TOPUP_ACCOUNT_TITLE');

  /// Ops helpline shown to patients (build with --dart-define=HELPLINE=...). Hidden when empty.
  static const helpline = String.fromEnvironment('HELPLINE', defaultValue: '+92 336 3635930');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
