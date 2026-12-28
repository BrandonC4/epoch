import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// An error with a sentence that can be shown to the player as it is.
class AppError implements Exception {
  const AppError(this.code, this.message);
  final String code;
  final String message;

  bool get isOffline => code == 'OFFLINE';

  static const offline = AppError('OFFLINE', 'epoch cannot be reached. Check your connection and try again.');
  static const unknown = AppError('UNKNOWN', 'That did not go through. Try again.');

  static AppError from(Object e) {
    if (e is AppError) return e;
    if (e is TimeoutException || e is SocketException || e is ClientException || e is AuthRetryableFetchException) {
      return offline;
    }
    if (e is PostgrestException) {
      // Raised by the server on purpose: `message` is a code, `details` a sentence.
      if (e.code == 'P0001' && e.details is String) return AppError(e.message, e.details! as String);
      if (e.code == 'PGRST301' || e.code == 'PGRST303') {
        return const AppError('NOT_AUTHENTICATED', 'Your session has ended. Sign in again.');
      }
      return unknown;
    }
    if (e is AuthException) return AppError(e.code ?? 'AUTH', _auth(e));
    return unknown;
  }

  static String _auth(AuthException e) => switch (e.code) {
        'invalid_credentials' => 'That email and password do not match.',
        'email_not_confirmed' => 'Confirm your email first.',
        'otp_expired' => 'That code is wrong or has expired. Request a new one.',
        'weak_password' => 'Use at least 10 characters, with letters and numbers.',
        'same_password' => 'Choose a password you have not used before.',
        'over_email_send_rate_limit' ||
        'over_request_rate_limit' =>
          'Too many attempts. Wait a minute and try again.',
        'user_already_exists' || 'email_exists' => 'That email is already registered. Sign in instead.',
        'email_address_invalid' || 'validation_failed' => 'Enter a valid email address.',
        _ => 'Sign-in is not available right now. Try again.',
      };

  @override
  String toString() => 'AppError($code)';
}

const _uuid = Uuid();
String newRequestKey() => _uuid.v4();

/// The only path from the client to game state.
class Api {
  Api(this._client);
  final SupabaseClient _client;

  static const _timeout = Duration(seconds: 15);

  Future<T> call<T>(String function, [Map<String, dynamic> params = const {}]) async {
    try {
      return await _client.rpc<dynamic>(function, params: params).timeout(_timeout) as T;
    } catch (e) {
      throw AppError.from(e);
    }
  }

  /// Sends a command with an idempotency key. A lost connection is retried once with the same key,
  /// so the command cannot apply twice.
  Future<T> command<T>(String function, [Map<String, dynamic> params = const {}, String? key]) async {
    final p = {...params, 'p_request': key ?? newRequestKey()};
    try {
      return await call<T>(function, p);
    } on AppError catch (e) {
      if (!e.isOffline) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return call<T>(function, p);
    }
  }
}

final supabaseProvider = Provider<SupabaseClient>((_) => Supabase.instance.client);
final apiProvider = Provider<Api>((ref) => Api(ref.watch(supabaseProvider)));

typedef Json = Map<String, dynamic>;
DateTime parseTime(Object? v) => DateTime.parse(v! as String).toUtc();
double parseNum(Object? v) => v == null ? 0 : (v as num).toDouble();
List<Json> parseList(Object? v) => ((v as List?) ?? const []).cast<Json>();
