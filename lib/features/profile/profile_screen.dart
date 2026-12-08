import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/app.dart';
import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/widgets/widgets.dart';
import '../authentication/auth_repository.dart';
import '../universities/tenant.dart';

final _payRecordsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('payment_records').select('id,description,amount_minor,currency,kind,occurred_on').eq('university_id', t.universityId).order('occurred_on', ascending: false));
});

final _myProfileProvider = FutureProvider.autoDispose<Json?>((ref) async {
  final sb = ref.watch(supabaseProvider);
  return sb.from('user_profiles').select('display_name').eq('user_id', sb.auth.currentUser!.id).maybeSingle();
});

final _serviceRequestsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  final sb = ref.watch(supabaseProvider);
  return asRows(await sb.from('service_requests').select('id,category,subject,status,created_at').eq('university_id', t.universityId).eq('user_id', sb.auth.currentUser!.id).order('created_at', ascending: false));
});

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tenant = ref.watch(tenantProvider);
    final profile = ref.watch(_myProfileProvider).valueOrNull;
    final memberships = ref.watch(membershipsProvider).valueOrNull ?? [];
    final active = memberships.where((m) => m.isActive).toList();
    final mode = ref.watch(themeModeProvider);
    final name = (profile?['display_name'] as String?) ?? '';
    return ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
      // Digital ID: identity facts come from the verified membership record, never from user-editable text.
      OmniCard(
        padding: const EdgeInsets.all(OmniSpace.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tenant.university.name, style: const TextStyle(fontWeight: FontWeight.w700))),
            if (tenant.university.isDemo) const DemoBadge(),
          ]),
          const SizedBox(height: 16),
          Text(name, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            StatusPill(switch (tenant.membership.role) { Role.student => 'Student', Role.faculty => 'Faculty', Role.universityAdmin => 'Administrator' }, color: OmniColors.violet),
            const StatusPill('Membership verified'),
          ]),
          if (tenant.membership.studentNumber != null) ...[
            const SizedBox(height: 12),
            Text('ID ${tenant.membership.studentNumber}', style: const TextStyle(fontFeatures: tabularFigures, color: OmniColors.onSurfaceVariant)),
          ],
        ]),
      ),
      const SizedBox(height: 8),
      const UnavailableCard(title: 'Tap-to-enter, barcode & wallet pass', requirement: 'Needs your university’s access-control (NFC/BLE) system and Apple/Google Wallet issuer credentials. This card is for identification in the app only.', icon: Icons.contactless_outlined),
      if (active.length > 1) ...[
        const SectionHeader('Switch university'),
        for (final m in active)
          RadioListTile<String>(
            value: m.universityId,
            groupValue: tenant.universityId,
            title: FutureBuilder(future: ref.read(supabaseProvider).from('universities').select('short_name').eq('id', m.universityId).maybeSingle(), builder: (_, s) => Text((s.data?['short_name'] as String?) ?? '…')),
            onChanged: (v) => ref.read(selectedUniversityIdProvider.notifier).state = v,
          ),
      ],
      const SectionHeader('Tuition & payments'),
      AsyncBody<List<Json>>(
        value: ref.watch(_payRecordsProvider),
        onRetry: () => ref.invalidate(_payRecordsProvider),
        isEmpty: (d) => d.isEmpty,
        emptyTitle: 'No payment records',
        emptyMessage: 'Records appear when your university’s finance system shares them.',
        builder: (rows) => Column(children: [
          for (final r in rows)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(r['description'] as String, style: const TextStyle(fontWeight: FontWeight.w600)), Text(r['occurred_on'] as String, style: const TextStyle(color: OmniColors.outline, fontSize: 12))])),
              Text(NumberFormat.simpleCurrency(name: r['currency'] as String).format((r['amount_minor'] as num) / 100), style: TextStyle(fontFeatures: tabularFigures, fontWeight: FontWeight.w700, color: r['kind'] == 'payment' ? OmniColors.tertiary : OmniColors.onSurface)),
            ]))),
        ]),
      ),
      const Text('Read-only mirror of your university’s records. Payments cannot be made in the app until a payment provider is integrated; a screen is never proof of payment.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
      SectionHeader('Student services', trailing: TextButton(onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const _NewRequest()), child: const Text('New request'))),
      AsyncBody<List<Json>>(
        value: ref.watch(_serviceRequestsProvider),
        onRetry: () => ref.invalidate(_serviceRequestsProvider),
        isEmpty: (d) => d.isEmpty,
        emptyTitle: 'No requests',
        builder: (rows) => Column(children: [
          for (final r in rows)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(r['subject'] as String, style: const TextStyle(fontWeight: FontWeight.w600)), Text(r['category'] as String, style: const TextStyle(color: OmniColors.outline, fontSize: 12))])),
              StatusPill((r['status'] as String).replaceAll('_', ' '), color: r['status'] == 'resolved' ? OmniColors.tertiary : OmniColors.warning),
            ]))),
        ]),
      ),
      const SectionHeader('Settings'),
      SegmentedButton<ThemeMode>(
        segments: const [ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode)), ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode)), ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.settings_suggest))],
        selected: {mode},
        onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).state = s.first,
      ),
      const SizedBox(height: 8),
      ListTile(leading: const Icon(Icons.checklist), title: const Text('Tasks & study plan'), onTap: () => context.push('/planner')),
      ListTile(leading: const Icon(Icons.assignment_outlined), title: const Text('Petitions'), onTap: () => context.push('/petitions')),
      ListTile(leading: const Icon(Icons.lock_outline), title: const Text('Messages'), onTap: () => context.push('/messages')),
      if (tenant.isAdmin) ListTile(leading: const Icon(Icons.admin_panel_settings_outlined), title: const Text('University administration'), onTap: () => context.push('/admin')),
      const Divider(),
      ListTile(leading: const Icon(Icons.logout), title: const Text('Sign out'), onTap: () => ref.read(authRepositoryProvider).signOut()),
    ]);
  }
}

class _NewRequest extends ConsumerStatefulWidget {
  const _NewRequest();
  @override
  ConsumerState<_NewRequest> createState() => _NewRequestState();
}

class _NewRequestState extends ConsumerState<_NewRequest> {
  final _subject = TextEditingController();
  final _body = TextEditingController();
  String _cat = 'registrar';
  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(tenantProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(OmniSpace.lg, OmniSpace.lg, OmniSpace.lg, MediaQuery.viewInsetsOf(context).bottom + OmniSpace.lg),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(
          value: _cat,
          decoration: const InputDecoration(labelText: 'Category'),
          items: [for (final c in ['registrar', 'finance', 'housing', 'it', 'health', 'other']) DropdownMenuItem(value: c, child: Text(c))],
          onChanged: (v) => setState(() => _cat = v ?? _cat),
        ),
        const SizedBox(height: 8),
        TextField(controller: _subject, maxLength: 150, decoration: const InputDecoration(labelText: 'Subject')),
        TextField(controller: _body, maxLines: 4, decoration: const InputDecoration(labelText: 'Details', alignLabelWithHint: true)),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: BusyButton(
            label: 'Submit request',
            onPressed: () async {
              if (_subject.text.trim().length < 3 || _body.text.trim().isEmpty) return showInfo(context, 'Add a subject and details.');
              try {
                final sb = ref.read(supabaseProvider);
                await sb.from('service_requests').insert({'university_id': tenant.universityId, 'user_id': sb.auth.currentUser!.id, 'category': _cat, 'subject': _subject.text.trim(), 'body': _body.text.trim()});
                ref.invalidate(_serviceRequestsProvider);
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
          ),
        ),
      ]),
    );
  }
}
