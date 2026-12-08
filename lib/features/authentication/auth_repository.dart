import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/data/providers.dart';

class AuthRepository {
  AuthRepository(this._sb);
  final SupabaseClient _sb;

  Future<void> signIn(String email, String password) async {
    await _sb.auth.signInWithPassword(email: email.trim(), password: password);
  }

  /// Returns true when a session exists immediately (email confirmation disabled); false when the user must confirm email.
  Future<bool> signUp(String email, String password, String displayName) async {
    final res = await _sb.auth.signUp(email: email.trim(), password: password, data: {'display_name': displayName.trim()});
    return res.session != null;
  }

  Future<void> sendPasswordReset(String email) => _sb.auth.resetPasswordForEmail(email.trim());

  /// University SSO (SAML) via Supabase SSO. Requires the SSO provider to be configured for the domain.
  Future<void> signInWithSso(String domain) async {
    await _sb.auth.signInWithSSO(domain: domain);
  }

  Future<void> signOut() => _sb.auth.signOut();

  Future<void> claimMembership(String universityId) async {
    await _sb.rpc('claim_membership', params: {'p_university': universityId});
  }
}

final authRepositoryProvider = Provider((ref) => AuthRepository(ref.watch(supabaseProvider)));
