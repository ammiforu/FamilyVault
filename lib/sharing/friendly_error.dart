import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sharing_crypto.dart';
import 'sharing_service.dart';

/// Turns an exception from sign-in, sharing or the server into a sentence a
/// person can act on. The technical details go to the debug log only.
String friendlyError(Object e) {
  debugPrint('FamilyVault error: $e');
  if (e is SharingException) return e.message;
  if (e is SharingCryptoException) {
    return e.message.toLowerCase().contains('passphrase')
        ? 'That sharing passphrase is not right. Check it and try again.'
        : 'Your sharing key could not be opened. Please try again.';
  }
  if (e is AuthException) {
    final code = (e.code ?? '').toLowerCase();
    final msg = e.message.toLowerCase();
    if (code.contains('otp_expired') || msg.contains('expired') || msg.contains('invalid')) {
      return 'That code has expired or is not right. Tap "Email me a code" to get a new one.';
    }
    if (code.contains('rate') || e.statusCode == '429' || msg.contains('rate limit')) {
      return 'Too many tries. Wait a minute, then try again.';
    }
    if (msg.contains('email')) return 'Check the email address and try again.';
    return 'Sign-in did not work. Please try again.';
  }
  if (e is PostgrestException) {
    if (e.code == 'PGRST205' || e.code == '42P01') {
      return 'The server is not fully set up for sharing yet. Ask whoever runs your server to apply the sharing setup.';
    }
    if (e.code == '23505') return 'That is already done.';
    if (e.code == '42501') return 'You do not have permission to do that.';
    return 'The server could not do that. Please try again.';
  }
  final s = e.toString().toLowerCase();
  if (s.contains('socket') || s.contains('failed host lookup') || s.contains('clientexception') ||
      s.contains('xmlhttprequest') || s.contains('network') || s.contains('timed out')) {
    return 'Could not reach the server. Check your internet connection and try again.';
  }
  return 'Something went wrong. Please try again.';
}
