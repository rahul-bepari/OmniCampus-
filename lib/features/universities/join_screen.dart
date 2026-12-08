import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../authentication/auth_repository.dart';
import 'tenant.dart';

/// Shown to signed-in users without an ACTIVE membership: request one, or wait for verification.
class JoinScreen extends ConsumerWidget {
  const JoinScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memberships = ref.watch(membershipsProvider);
    final unis = ref.watch(publicUniversitiesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('University membership'),
        actions: [TextButton(onPressed: () => ref.read(authRepositoryProvider).signOut(), child: const Text('Sign out'))],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(OmniSpace.lg), children: [
            const Text(
              'Your account is not yet linked to an active university. Request membership using your university email; '
              'your university verifies enrolment before you can see academic data.',
              style: TextStyle(color: OmniColors.onSurfaceVariant),
            ),
            const SizedBox(height: OmniSpace.md),
            AsyncBody<List<Membership>>(
              value: memberships,
              onRetry: () => ref.invalidate(membershipsProvider),
              builder: (ms) => AsyncBody<List<PublicUniversity>>(
                value: unis,
                onRetry: () => ref.invalidate(publicUniversitiesProvider),
                builder: (all) => Column(children: [
                  for (final u in all)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OmniCard(
                        child: Row(children: [
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            if (u.isDemo) const Padding(padding: EdgeInsets.only(top: 4), child: DemoBadge()),
                          ])),
                          Builder(builder: (_) {
                            final m = ms.where((m) => m.universityId == u.id).firstOrNull;
                            if (m != null) {
                              return StatusPill(m.status == 'pending' ? 'Awaiting verification' : m.status, color: m.status == 'pending' ? OmniColors.warning : OmniColors.error);
                            }
                            return BusyButton(
                              label: 'Request',
                              onPressed: () async {
                                try {
                                  await ref.read(authRepositoryProvider).claimMembership(u.id);
                                  ref.invalidate(membershipsProvider);
                                } catch (e) {
                                  if (context.mounted) showError(context, e);
                                }
                              },
                            );
                          }),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: OmniSpace.md),
            OutlinedButton.icon(onPressed: () => ref.invalidate(membershipsProvider), icon: const Icon(Icons.refresh), label: const Text('Check status')),
          ]),
        ),
      ),
    );
  }
}

class LoadingScreen extends ConsumerWidget {
  const LoadingScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(activeTenantProvider);
    return Scaffold(
      body: t.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(membershipsProvider)),
        data: (_) => const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}
