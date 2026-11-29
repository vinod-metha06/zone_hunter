import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  /// Active project credentials
  static const String _defaultUrl = 'https://cmwwecjtpwgjpcqhwpsr.supabase.co';
  static const String _defaultAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNtd3dlY2p0cHdnanBjcWh3cHNyIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTU4OTEzMDEsImV4cCI6MjExMTQ2NzMwMX0.e8oxDEUobUBlc7Fc1T9Qn3oi3NSAnSRoHyOf57Nv09Y';

  // Compile-time environment variable overrides
  static const String _envUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _envAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  // Runtime overrides (e.g. set via in-app configuration dialog)
  static String? _runtimeUrl;
  static String? _runtimeAnonKey;

  /// Active Supabase Project URL
  static String get url {
    if (_runtimeUrl != null && _runtimeUrl!.isNotEmpty) return _runtimeUrl!;
    if (_envUrl.isNotEmpty) return _envUrl;
    return _defaultUrl;
  }

  /// Active Supabase Anonymous Key
  static String get anonKey {
    if (_runtimeAnonKey != null && _runtimeAnonKey!.isNotEmpty) return _runtimeAnonKey!;
    if (_envAnonKey.isNotEmpty) return _envAnonKey;
    return _defaultAnonKey;
  }

  /// Whether Supabase credentials have been configured (not using default placeholders)
  static bool get isConfigured {
    final currentUrl = url.trim();
    final currentKey = anonKey.trim();
    return currentUrl.isNotEmpty &&
        currentKey.isNotEmpty &&
        !currentUrl.contains('xyzcompany.supabase.co') &&
        !currentKey.contains('public-anon-key-here');
  }

  /// Update credentials at runtime and re-initialize Supabase client
  static Future<bool> updateCredentials({
    required String newUrl,
    required String newAnonKey,
  }) async {
    _runtimeUrl = newUrl.trim();
    _runtimeAnonKey = newAnonKey.trim();

    try {
      // Re-initialize Supabase client with new credentials
      await Supabase.initialize(
        url: _runtimeUrl!,
        anonKey: _runtimeAnonKey!,
      );
      debugPrint("Supabase re-initialized successfully with URL: $_runtimeUrl");
      return true;
    } catch (e) {
      debugPrint("Failed to initialize Supabase with new credentials: $e");
      return false;
    }
  }
}
