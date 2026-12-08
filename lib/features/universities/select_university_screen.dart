import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'tenant.dart';

class SelectUniversityScreen extends ConsumerStatefulWidget {
  const SelectUniversityScreen({super.key});
  @override
  ConsumerState<SelectUniversityScreen> createState() => _SelectUniversityScreenState();
}

class _SelectUniversityScreenState extends ConsumerState<SelectUniversityScreen> {
  String _q = '';
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(publicUniversitiesProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(OmniSpace.lg),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: OmniColors.primaryContainer, borderRadius: BorderRadius.circular(OmniRadius.base)),
                    child: const Icon(Icons.bolt, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Text('OmniCampus', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5)),
                ]),
                const SizedBox(height: OmniSpace.lg),
                Text('Find your university', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.8)),
                const SizedBox(height: 4),
                const Text('Sign-in and what you can see depend on your verified university membership.', style: TextStyle(color: OmniColors.onSurfaceVariant)),
                const SizedBox(height: OmniSpace.md),
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search universities',
                  ),
                  onChanged: (v) => setState(() => _q = v),
                ),
                const SizedBox(height: OmniSpace.md),
                Expanded(
                  child: AsyncBody<List<PublicUniversity>>(
                    value: list,
                    onRetry: () => ref.invalidate(publicUniversitiesProvider),
                    isEmpty: (d) => d.isEmpty,
                    emptyTitle: 'No universities are available yet',
                    emptyMessage: 'Ask your university to contact OmniCampus to get onboarded.',
                    builder: (all) {
                      final shown = all.where((u) => _q.isEmpty || u.name.toLowerCase().contains(_q.toLowerCase())).toList();
                      if (shown.isEmpty) return const EmptyState(title: 'No matches', icon: Icons.search_off);
                      return ListView.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final u = shown[i];
                          final sel = _selected == u.id;
                          return OmniCard(
                            onTap: () => setState(() => _selected = u.id),
                            child: Row(children: [
                              CircleAvatar(backgroundColor: parseHex(u.accent), child: Text(u.shortName.characters.first, style: const TextStyle(color: Colors.white))),
                              const SizedBox(width: 12),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                const SizedBox(height: 4),
                                Wrap(spacing: 6, children: [
                                  if (u.isDemo) const DemoBadge(),
                                  if (u.ssoEnabled) const StatusPill('SSO available', color: OmniColors.tertiary),
                                ]),
                              ])),
                              Icon(sel ? Icons.check_circle : Icons.circle_outlined, color: sel ? OmniColors.tertiary : OmniColors.outline),
                            ]),
                          );
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: OmniSpace.md),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _selected == null ? null : () => context.go('/sign-in?university=$_selected'),
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('Continue'),
                  ),
                ),
                const SizedBox(height: 8),
                const Center(child: Text("Can't find your institution? Ask your registrar to onboard it.", style: TextStyle(color: OmniColors.outline, fontSize: 12))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
