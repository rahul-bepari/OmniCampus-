import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/errors/app_exception.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';

class Citation {
  Citation(this.title, this.section, this.excerpt);
  final String title;
  final String? section;
  final String excerpt;
}

class ChatMsg {
  ChatMsg({required this.fromUser, required this.text, this.citations = const [], this.status = 'ok'});
  final bool fromUser;
  final String text;
  final List<Citation> citations;
  final String status;
}

/// Calls the server-side function; no provider key or model name exists in the client.
class AssistantController extends StateNotifier<List<ChatMsg>> {
  AssistantController(this.ref) : super([]);
  final Ref ref;
  String? _conversationId;
  bool busy = false;

  Future<void> ask(String universityId, String question) async {
    state = [...state, ChatMsg(fromUser: true, text: question)];
    try {
      final res = await ref.read(supabaseProvider).functions.invoke('ai-assistant', body: {
        'university_id': universityId,
        'question': question,
        if (_conversationId != null) 'conversation_id': _conversationId,
      });
      final d = (res.data as Map).cast<String, dynamic>();
      _conversationId = d['conversation_id'] as String? ?? _conversationId;
      final cites = ((d['citations'] as List?) ?? []).cast<Map>().map((c) => Citation(c['title'] as String, c['section'] as String?, c['excerpt'] as String)).toList();
      state = [...state, ChatMsg(fromUser: false, text: (d['answer'] as String?) ?? 'No answer returned.', citations: cites, status: (d['status'] as String?) ?? 'ok')];
    } catch (e) {
      state = [...state, ChatMsg(fromUser: false, text: '${AppException.from(e).message} The assistant is unavailable right now; official answers are in your syllabus and registrar pages.', status: 'error')];
    }
  }
}

final assistantProvider = StateNotifierProvider.autoDispose<AssistantController, List<ChatMsg>>((ref) => AssistantController(ref));

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});
  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final _ctrl = TextEditingController();
  bool _busy = false;

  Future<void> _send(String q) async {
    q = q.trim();
    if (q.length < 3 || _busy) return;
    _ctrl.clear();
    setState(() => _busy = true);
    await ref.read(assistantProvider.notifier).ask(ref.read(tenantProvider).universityId, q);
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final msgs = ref.watch(assistantProvider);
    final flags = ref.watch(tenantProvider);
    return Scaffold(
      appBar: AppBar(title: const Row(children: [Icon(Icons.auto_awesome, size: 18), SizedBox(width: 8), Text('Omni AI')])),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(OmniSpace.margin, 0, OmniSpace.margin, 8),
          child: Row(children: [
            const StatusPill('Answers only from official sources', color: OmniColors.tertiary),
            const SizedBox(width: 8),
            Flexible(child: Text(flags.university.shortName, style: const TextStyle(color: OmniColors.outline, fontSize: 12), overflow: TextOverflow.ellipsis)),
          ]),
        ),
        Expanded(
          child: msgs.isEmpty
              ? ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
                  const Text('Suggested', style: TextStyle(color: OmniColors.outline)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    ActionChip(avatar: const Icon(Icons.event_busy, size: 16), label: const Text('Late submission policy'), onPressed: () => _send('What is the late submission policy?')),
                    ActionChip(avatar: const Icon(Icons.pending_actions, size: 16), label: const Text('Assignments this week'), onPressed: () => context.go('/academics?tab=assignments')),
                    ActionChip(avatar: const Icon(Icons.navigation, size: 16), label: const Text('Find a campus location'), onPressed: () => context.go('/campus')),
                  ]),
                  const SizedBox(height: 16),
                  const Text('Omni AI answers using documents your university has published for your role and cites them. If it cannot find a source it says so. It never sees your private messages, and it cannot see grades or balances.', style: TextStyle(color: OmniColors.onSurfaceVariant)),
                ])
              : ListView.builder(
                  padding: const EdgeInsets.all(OmniSpace.margin),
                  itemCount: msgs.length + (_busy ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == msgs.length) return const Padding(padding: EdgeInsets.all(12), child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))));
                    final m = msgs[i];
                    return Align(
                      alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 560),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: m.fromUser ? OmniColors.primaryContainer : OmniColors.surfaceContainer,
                          borderRadius: BorderRadius.circular(OmniRadius.lg),
                          border: m.fromUser ? null : Border.all(color: OmniColors.hairline),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (!m.fromUser && m.status != 'ok') Padding(padding: const EdgeInsets.only(bottom: 6), child: StatusPill(_statusLabel(m.status), color: OmniColors.warning)),
                          SelectableText(m.text),
                          for (final c in m.citations)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: OmniColors.surface, borderRadius: BorderRadius.circular(OmniRadius.base)),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  const Icon(Icons.description_outlined, size: 16),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text('${c.title}${c.section != null ? ' — ${c.section}' : ''}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                                ]),
                              ),
                            ),
                        ]),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(OmniSpace.margin, 4, OmniSpace.margin, 8),
            child: Row(children: [
              Expanded(child: TextField(controller: _ctrl, maxLength: 1000, decoration: const InputDecoration(hintText: 'Ask about policies, deadlines, courses…', counterText: ''), onSubmitted: _send)),
              const SizedBox(width: 8),
              IconButton.filled(tooltip: 'Send', onPressed: _busy ? null : () => _send(_ctrl.text), icon: const Icon(Icons.arrow_upward)),
            ]),
          ),
        ),
      ]),
    );
  }

  String _statusLabel(String s) => switch (s) {
        'no_sources' => 'Not verified',
        'provider_unconfigured' => 'AI provider not configured',
        'provider_error' => 'AI temporarily unavailable',
        'quota_exhausted' => 'Daily limit reached',
        _ => 'Unavailable',
      };
}
