import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/utils/csv.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';

class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = [
      (Icons.campaign_outlined, 'Announcements', 'Publish official notices', '/admin/announcements'),
      (Icons.group_outlined, 'Members & roles', 'Approve and manage memberships', '/admin/members'),
      (Icons.upload_file, 'Data import', 'Departments and courses from CSV', '/admin/imports'),
      (Icons.palette_outlined, 'Branding & configuration', 'Accent colour, AI limits', '/admin/settings'),
      (Icons.hub_outlined, 'Integrations', 'SSO, SIS, LMS, payments, push', '/admin/integrations'),
      (Icons.fact_check_outlined, 'Audit log', 'Who changed what', '/admin/audit'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('University administration')),
      body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        const Text('Every action here is checked again on the server and recorded in the audit log.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
        const SizedBox(height: 12),
        for (final t in tiles)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(onTap: () => context.push(t.$4), child: Row(children: [Icon(t.$1), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t.$2, style: const TextStyle(fontWeight: FontWeight.w600)), Text(t.$3, style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13))])), const Icon(Icons.chevron_right)]))),
      ]),
    );
  }
}

final _adminAnnouncementsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('announcements').select('id,title,published_at').eq('university_id', t.universityId).order('published_at', ascending: false).limit(20));
});

class AdminAnnouncementsScreen extends ConsumerStatefulWidget {
  const AdminAnnouncementsScreen({super.key});
  @override
  ConsumerState<AdminAnnouncementsScreen> createState() => _AdminAnnouncementsState();
}

class _AdminAnnouncementsState extends ConsumerState<AdminAnnouncementsScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    final t = _title.text.trim(), b = _body.text.trim();
    if (t.isEmpty || b.isEmpty) return showInfo(context, 'Enter a title and message.');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Publish to all members?'),
        content: Text('“$t” will be sent as an official announcement and notification to every active member. This cannot be unpublished from the app.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Publish'))],
      ),
    );
    if (ok != true) return;
    try {
      final sb = ref.read(supabaseProvider);
      await sb.from('announcements').insert({'university_id': ref.read(tenantProvider).universityId, 'title': t, 'body': b, 'published_by': sb.auth.currentUser!.id});
      _title.clear();
      _body.clear();
      ref.invalidate(_adminAnnouncementsProvider);
      if (mounted) showInfo(context, 'Published.');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Announcements')),
        body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
          TextField(controller: _title, maxLength: 120, decoration: const InputDecoration(labelText: 'Title')),
          TextField(controller: _body, maxLines: 5, decoration: const InputDecoration(labelText: 'Message', alignLabelWithHint: true)),
          const SizedBox(height: 8),
          BusyButton(label: 'Review & publish', icon: Icons.campaign, onPressed: _publish),
          const SectionHeader('Recently published'),
          AsyncBody<List<Json>>(
            value: ref.watch(_adminAnnouncementsProvider),
            onRetry: () => ref.invalidate(_adminAnnouncementsProvider),
            isEmpty: (d) => d.isEmpty,
            emptyTitle: 'Nothing published yet',
            builder: (rows) => Column(children: [for (final r in rows) ListTile(title: Text(r['title'] as String), subtitle: Text(DateFormat('d MMM yyyy HH:mm').format(DateTime.parse(r['published_at'] as String).toLocal())))]),
          ),
        ]),
      );
}

final _membersProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  final sb = ref.watch(supabaseProvider);
  final ms = asRows(await sb.from('university_memberships').select('id,user_id,role,status,student_number').eq('university_id', t.universityId).order('status'));
  final ids = ms.map((m) => m['user_id'] as String).toList();
  final names = ids.isEmpty ? <dynamic, dynamic>{} : {for (final p in asRows(await sb.from('user_profiles').select('user_id,display_name').inFilter('user_id', ids))) p['user_id']: p['display_name']};
  return [for (final m in ms) {...m, 'name': names[m['user_id']] ?? 'Unknown'}];
});

class AdminMembersScreen extends ConsumerWidget {
  const AdminMembersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.read(supabaseProvider).auth.currentUser!.id;
    Future<void> set(Json m, String role, String status, {String? number}) async {
      try {
        await ref.read(supabaseProvider).rpc('admin_set_membership', params: {'p_membership': m['id'], 'p_role': role, 'p_status': status, if (number != null) 'p_student_number': number});
        ref.invalidate(_membersProvider);
      } catch (e) {
        if (context.mounted) showError(context, e);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Members & roles')),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(_membersProvider.future),
        child: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
          const Text('Approve only people whose enrolment or employment you have verified. Platform-level roles cannot be granted here.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
          const SizedBox(height: 8),
          AsyncBody<List<Json>>(
            value: ref.watch(_membersProvider),
            onRetry: () => ref.invalidate(_membersProvider),
            isEmpty: (d) => d.isEmpty,
            emptyTitle: 'No members',
            builder: (rows) => Column(children: [
              for (final m in rows)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${m['name']}${m['user_id'] == me ? ' (you)' : ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${m['role']}${m['student_number'] != null ? ' · ${m['student_number']}' : ''}', style: const TextStyle(color: OmniColors.outline, fontSize: 12)),
                  ])),
                  StatusPill(m['status'] as String, color: switch (m['status']) { 'active' => OmniColors.tertiary, 'pending' => OmniColors.warning, _ => OmniColors.error }),
                  if (m['user_id'] != me)
                    PopupMenuButton<String>(
                      tooltip: 'Actions',
                      onSelected: (a) {
                        switch (a) {
                          case 'approve': set(m, m['role'] as String, 'active');
                          case 'suspend': set(m, m['role'] as String, 'suspended');
                          case 'faculty': set(m, 'faculty', m['status'] as String);
                          case 'student': set(m, 'student', m['status'] as String);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'approve', child: Text('Approve / activate')),
                        PopupMenuItem(value: 'suspend', child: Text('Suspend')),
                        PopupMenuItem(value: 'faculty', child: Text('Set role: faculty')),
                        PopupMenuItem(value: 'student', child: Text('Set role: student')),
                      ],
                    ),
                ]))),
            ]),
          ),
        ]),
      ),
    );
  }
}

class AdminImportScreen extends ConsumerStatefulWidget {
  const AdminImportScreen({super.key});
  @override
  ConsumerState<AdminImportScreen> createState() => _AdminImportState();
}

class _AdminImportState extends ConsumerState<AdminImportScreen> {
  String _kind = 'departments';
  final _csv = TextEditingController();
  String? _jobId;
  List<Json> _preview = [];
  Map<String, dynamic>? _summary;
  bool _committed = false;

  @override
  void dispose() {
    _csv.dispose();
    super.dispose();
  }

  Future<void> _stage() async {
    final rows = parseCsv(_csv.text);
    if (rows.isEmpty) return showInfo(context, 'Paste a CSV with a header row and at least one data row.');
    try {
      final sb = ref.read(supabaseProvider);
      final tenant = ref.read(tenantProvider);
      _jobId ??= (await sb.from('data_import_jobs').insert({'university_id': tenant.universityId, 'kind': _kind, 'created_by': sb.auth.currentUser!.id}).select('id').single())['id'] as String;
      final res = await sb.rpc('import_stage', params: {'p_job': _jobId, 'p_rows': rows});
      final preview = asRows(await sb.from('data_import_rows').select('row_no,data,errors').eq('job_id', _jobId!).order('row_no'));
      setState(() {
        _summary = (res as Map).cast<String, dynamic>();
        _preview = preview;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _commit() async {
    try {
      final res = await ref.read(supabaseProvider).rpc('import_commit', params: {'p_job': _jobId});
      setState(() => _committed = true);
      if (mounted) showInfo(context, 'Imported ${(res as Map)['inserted']} records.');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final errors = (_summary?['rows_with_errors'] as num?)?.toInt() ?? 0;
    final hint = _kind == 'departments' ? 'code,name\nPHYS,Physics' : 'code,title,credits,department_code,description\nCS 300,Compilers,4,CS,Build a compiler';
    return Scaffold(
      appBar: AppBar(title: const Text('Data import')),
      body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'departments', label: Text('Departments')), ButtonSegment(value: 'courses', label: Text('Courses'))],
          selected: {_kind},
          onSelectionChanged: _committed || _jobId != null ? null : (s) => setState(() => _kind = s.first),
        ),
        const SizedBox(height: 8),
        TextField(controller: _csv, maxLines: 8, enabled: !_committed, decoration: InputDecoration(labelText: 'Paste CSV', hintText: hint, alignLabelWithHint: true)),
        const SizedBox(height: 8),
        Row(children: [
          BusyButton(label: 'Validate & preview', icon: Icons.rule, onPressed: _committed ? null : _stage),
          const SizedBox(width: 8),
          if (_summary != null && errors == 0 && !_committed) BusyButton(label: 'Commit import', icon: Icons.check, onPressed: _commit),
        ]),
        const SizedBox(height: 8),
        const Text('Nothing is written until you commit. Existing records are never overwritten; rows that already exist are reported as errors. Sensitive student records (grades, attendance, balances) are not importable here.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
        if (_summary != null) ...[
          SectionHeader('Preview — ${_summary!['rows']} rows, $errors with errors'),
          for (final r in _preview)
            Padding(padding: const EdgeInsets.only(bottom: 6), child: OmniCard(accentBar: (r['errors'] as List).isEmpty ? OmniColors.tertiary : OmniColors.error, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Row ${r['row_no']}: ${(r['data'] as Map).values.take(3).join(' · ')}'),
              for (final e in (r['errors'] as List)) Text('• $e', style: const TextStyle(color: OmniColors.error, fontSize: 12)),
            ]))),
        ],
        if (_committed) const Padding(padding: EdgeInsets.only(top: 12), child: StatusPill('Committed')),
      ]),
    );
  }
}

final _auditProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('audit_events').select('id,action,entity_type,created_at,details').eq('university_id', t.universityId).order('created_at', ascending: false).limit(100));
});

class AdminAuditScreen extends ConsumerWidget {
  const AdminAuditScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Audit log')),
        body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
          AsyncBody<List<Json>>(
            value: ref.watch(_auditProvider),
            onRetry: () => ref.invalidate(_auditProvider),
            isEmpty: (d) => d.isEmpty,
            emptyTitle: 'No audit events',
            builder: (rows) => Column(children: [for (final r in rows) ListTile(dense: true, title: Text(r['action'] as String), subtitle: Text('${r['entity_type']} · ${DateFormat('d MMM yyyy HH:mm').format(DateTime.parse(r['created_at'] as String).toLocal())}'))]),
          ),
        ]),
      );
}

class AdminSettingsScreen extends ConsumerStatefulWidget {
  const AdminSettingsScreen({super.key});
  @override
  ConsumerState<AdminSettingsScreen> createState() => _AdminSettingsState();
}

class _AdminSettingsState extends ConsumerState<AdminSettingsScreen> {
  late final TextEditingController _accent = TextEditingController(text: '#${ref.read(tenantProvider).accent.value.toRadixString(16).substring(2).toUpperCase()}');
  late final TextEditingController _limit = TextEditingController(text: '${ref.read(tenantProvider).config['ai_daily_limit'] ?? 30}');
  @override
  void dispose() {
    _accent.dispose();
    _limit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Branding & configuration')),
        body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
          TextField(controller: _accent, decoration: const InputDecoration(labelText: 'Accent colour (#RRGGBB)')),
          const SizedBox(height: 12),
          TextField(controller: _limit, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'AI assistant requests per user per day')),
          const SizedBox(height: 8),
          const Text('Changes are versioned; the previous version is kept in the settings history.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
          const SizedBox(height: 12),
          BusyButton(
            label: 'Save',
            onPressed: () async {
              final hex = _accent.text.trim();
              final limit = int.tryParse(_limit.text.trim());
              if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return showInfo(context, 'Use a colour like #4F46E5.');
              if (limit == null || limit < 0 || limit > 1000) return showInfo(context, 'Limit must be 0–1000.');
              try {
                final t = ref.read(tenantProvider);
                await ref.read(supabaseProvider).from('university_settings').update({'branding': {'accent': hex}, 'config': {...t.config, 'ai_daily_limit': limit}}).eq('university_id', t.universityId);
                ref.invalidate(activeTenantProvider);
                if (context.mounted) showInfo(context, 'Saved.');
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
          ),
        ]),
      );
}

final _integrationsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('integration_configs').select('kind,enabled').eq('university_id', t.universityId));
});

class AdminIntegrationsScreen extends ConsumerWidget {
  const AdminIntegrationsScreen({super.key});
  static const _info = {
    'sso_saml': ('University SSO (SAML)', 'Needs your IdP metadata and a Supabase SSO provider.'),
    'sis_api': ('Student information system', 'Needs an API or scheduled export from your registrar.'),
    'lms_canvas': ('Learning management system', 'Needs LMS API credentials approved by your IT office.'),
    'payments': ('Payments', 'Needs a payment provider account; verified server-side by webhook.'),
    'push_fcm': ('Push notifications', 'Needs a Firebase project and service account.'),
    'ai_provider': ('AI provider', 'Set as server secrets on the Edge Function, not here.'),
  };
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = {for (final r in ref.watch(_integrationsProvider).valueOrNull ?? <Json>[]) r['kind']: r['enabled'] == true};
    return Scaffold(
      appBar: AppBar(title: const Text('Integrations')),
      body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        const Text('Secrets are never stored in the database; only a reference name. See docs/INTEGRATIONS.md for activation steps.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
        const SizedBox(height: 8),
        for (final e in _info.entries)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(e.value.$1, style: const TextStyle(fontWeight: FontWeight.w600)), Text(e.value.$2, style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13))])),
            StatusPill(configured[e.key] == true ? 'Enabled' : 'Not active', color: configured[e.key] == true ? OmniColors.tertiary : OmniColors.outline),
          ]))),
      ]),
    );
  }
}
