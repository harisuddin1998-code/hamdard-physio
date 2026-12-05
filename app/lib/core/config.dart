/// Pass at build/run time:
///   flutter run --dart-define=SUPABASE_URL=https://xxx.supabase.co --dart-define=SUPABASE_ANON_KEY=eyJ...
class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Platform's Easypaisa/JazzCash account doctors send top-ups to (shown on the top-up screen).
  static const topupAccountNo = String.fromEnvironment('TOPUP_ACCOUNT_NO', defaultValue: '0300-0000000');
  static const topupAccountTitle = String.fromEnvironment('TOPUP_ACCOUNT_TITLE', defaultValue: 'Hum-Dard Health');

  /// Ops helpline shown to patients.
  static const helpline = String.fromEnvironment('HELPLINE', defaultValue: '+92 300 0000000');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
