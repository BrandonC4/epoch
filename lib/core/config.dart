/// Build-time configuration, supplied with `--dart-define-from-file=env/<name>.json`.
abstract final class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isValid => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;
}
