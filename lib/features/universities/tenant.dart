import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/data/providers.dart';

enum Role { student, faculty, universityAdmin }

Role parseRole(String s) => switch (s) {
      'faculty' => Role.faculty,
      'university_admin' => Role.universityAdmin,
      _ => Role.student,
    };

Color parseHex(String? hex, {Color fallback = const Color(0xFF4F46E5)}) {
  if (hex == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return fallback;
  return Color(int.parse('FF${hex.substring(1)}', radix: 16));
}

class PublicUniversity {
  PublicUniversity({required this.id, required this.slug, required this.name, required this.shortName, required this.accent, required this.isDemo, this.ssoDomain});
  final String id, slug, name, shortName, accent;
  final bool isDemo;
  final String? ssoDomain;
  bool get ssoEnabled => ssoDomain != null;
  factory PublicUniversity.fromJson(Json j) => PublicUniversity(
        id: j['id'] as String,
        slug: j['slug'] as String,
        name: j['name'] as String,
        shortName: j['short_name'] as String,
        accent: (j['accent'] as String?) ?? '#4F46E5',
        isDemo: j['is_demo'] == true,
        ssoDomain: j['sso_domain'] as String?,
      );
}

final publicUniversitiesProvider = FutureProvider.autoDispose<List<PublicUniversity>>((ref) async {
  final data = await ref.watch(supabaseProvider).rpc('list_public_universities');
  return asRows(data).map(PublicUniversity.fromJson).toList();
});

class Membership {
  Membership({required this.id, required this.universityId, required this.role, required this.status, this.studentNumber, this.programId});
  final String id, universityId, status;
  final Role role;
  final String? studentNumber, programId;
  bool get isActive => status == 'active';
  factory Membership.fromJson(Json j) => Membership(
        id: j['id'] as String,
        universityId: j['university_id'] as String,
        role: parseRole(j['role'] as String),
        status: j['status'] as String,
        studentNumber: j['student_number'] as String?,
        programId: j['program_id'] as String?,
      );
}

/// The signed-in user's memberships. The server (RLS) decides what they can see; the client never picks a tenant by id alone.
final membershipsProvider = FutureProvider<List<Membership>>((ref) async {
  if (ref.watch(sessionProvider) == null) return [];
  final data = await ref.watch(supabaseProvider).from('university_memberships').select('id,university_id,role,status,student_number,program_id');
  return asRows(data).map(Membership.fromJson).toList();
});

/// User's explicit choice when they belong to several universities.
final selectedUniversityIdProvider = StateProvider<String?>((ref) => null);

class TenantContext {
  TenantContext({required this.membership, required this.university, required this.timezone, required this.accent, required this.config});
  final Membership membership;
  final PublicUniversity university;
  final String timezone;
  final Color accent;
  final Json config;
  String get universityId => membership.universityId;
  bool get isAdmin => membership.role == Role.universityAdmin;
  bool get isFaculty => membership.role == Role.faculty;
  bool get isStudent => membership.role == Role.student;
}

/// Resolves the active tenant from validated memberships. Null until the user has an ACTIVE membership.
final activeTenantProvider = FutureProvider<TenantContext?>((ref) async {
  final memberships = await ref.watch(membershipsProvider.future);
  final active = memberships.where((m) => m.isActive).toList();
  if (active.isEmpty) return null;
  final chosen = ref.watch(selectedUniversityIdProvider);
  final m = active.firstWhere((m) => m.universityId == chosen, orElse: () => active.first);
  final sb = ref.watch(supabaseProvider);
  final u = await sb.from('universities').select('id,slug,name,short_name,timezone,is_demo').eq('id', m.universityId).single();
  final s = await sb.from('university_settings').select('branding,config,sso_domain').eq('university_id', m.universityId).maybeSingle();
  final pub = PublicUniversity.fromJson({
    ...u,
    'accent': (s?['branding'] as Map?)?['accent'] ?? '#4F46E5',
    'sso_domain': s?['sso_domain'],
  });
  return TenantContext(
    membership: m,
    university: pub,
    timezone: (u['timezone'] as String?) ?? 'UTC',
    accent: parseHex(pub.accent),
    config: ((s?['config'] as Map?) ?? {}).cast<String, dynamic>(),
  );
});

/// Convenience for screens that only render once a tenant exists (router guarantees it).
final tenantProvider = Provider<TenantContext>((ref) {
  final t = ref.watch(activeTenantProvider).valueOrNull;
  if (t == null) throw StateError('No active tenant');
  return t;
});
