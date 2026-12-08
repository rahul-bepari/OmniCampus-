/// Compile-time configuration (use --dart-define-from-file). Only PUBLIC values belong here.
class AppEnv {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static bool get isConfigured =>
      (supabaseUrl.startsWith('https://') || supabaseUrl.startsWith('http://127.0.0.1') || supabaseUrl.startsWith('http://localhost')) &&
      supabaseAnonKey.isNotEmpty;
}
