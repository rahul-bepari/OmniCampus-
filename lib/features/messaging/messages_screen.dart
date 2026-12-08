import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'messaging_crypto.dart';

final messagingCryptoProvider = Provider<MessagingCrypto>((ref) => const UnavailableMessagingCrypto());

class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final crypto = ref.watch(messagingCryptoProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Messages')),
      body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        OmniCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.lock_outline), const SizedBox(width: 8), const Text('Private messaging', style: TextStyle(fontWeight: FontWeight.w700)), const SizedBox(width: 8), StatusPill(crypto.state == SecurityState.unavailable ? 'Not active' : 'Encrypted', color: crypto.state == SecurityState.unavailable ? OmniColors.warning : OmniColors.tertiary)]),
            const SizedBox(height: 8),
            Text(crypto.explanation, style: const TextStyle(color: OmniColors.onSurfaceVariant)),
          ]),
        ),
        const SectionHeader('How private conversations work here'),
        const OmniCard(
          child: Text(
            '• Message history will live only on your device, encrypted at rest.\n'
            '• The delivery service only handles encrypted envelopes and deletes them after delivery or expiry.\n'
            '• Delivered, verified and encrypted labels will appear only when they are cryptographically true.\n'
            '• Recipients can keep copies (screenshots, other devices); deleting for others is a request, not a guarantee.',
            style: TextStyle(color: OmniColors.onSurfaceVariant, height: 1.5),
          ),
        ),
        const SectionHeader('Faculty advising'),
        OmniCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Private conversation ≠ official record', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            const Text(
              'An advising chat will be a private encrypted conversation that your university cannot read or retain. '
              'Anything that must be official (prerequisite overrides, sign-offs) goes through the separate, audited petition workflow.',
              style: TextStyle(color: OmniColors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: () => context.push('/petitions'), icon: const Icon(Icons.assignment_outlined), label: const Text('Open petitions')),
          ]),
        ),
        const SectionHeader('Study pods'),
        const UnavailableCard(title: 'Encrypted study pods, files and voice', requirement: 'Group messaging needs the selected protocol library (licensing decision pending) and the delivery service deployed. Voice and shared whiteboard additionally need a real-time media provider.', icon: Icons.groups_outlined),
      ]),
    );
  }
}
