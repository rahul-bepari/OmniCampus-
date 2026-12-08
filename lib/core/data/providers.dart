import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

/// Emits on sign-in / sign-out / token refresh. Starts with the restored session.
final authStateProvider = StreamProvider<AuthState>((ref) {
  final auth = ref.watch(supabaseProvider).auth;
  return auth.onAuthStateChange;
});

final sessionProvider = Provider<Session?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(supabaseProvider).auth.currentSession;
});

typedef Json = Map<String, dynamic>;

List<Json> asRows(dynamic data) => (data as List).cast<Json>();
