import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';

final _communitiesProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  final sb = ref.watch(supabaseProvider);
  final rows = asRows(await sb.from('communities').select('id,name,kind,is_private').eq('university_id', t.universityId).order('name'));
  final mine = asRows(await sb.from('community_memberships').select('community_id')).map((r) => r['community_id']).toSet();
  return [for (final r in rows) {...r, 'joined': mine.contains(r['id'])}];
});

final _selectedCommunityProvider = StateProvider.autoDispose<String?>((ref) => null);

final _announcementsFeedProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('announcements').select('id,title,body,published_at').eq('university_id', t.universityId).order('published_at', ascending: false).limit(3));
});

final _postsProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, communityId) async {
  final sb = ref.watch(supabaseProvider);
  final posts = asRows(await sb.from('posts').select('id,author_id,body,created_at').eq('community_id', communityId).isFilter('deleted_at', null).order('created_at', ascending: false).limit(50));
  if (posts.isEmpty) return [];
  final ids = posts.map((p) => p['author_id'] as String).toSet().toList();
  final names = {for (final p in asRows(await sb.from('user_profiles').select('user_id,display_name').inFilter('user_id', ids))) p['user_id']: p['display_name']};
  final reacted = asRows(await sb.from('reactions').select('post_id').eq('user_id', sb.auth.currentUser!.id)).map((r) => r['post_id']).toSet();
  final counts = <String, int>{};
  for (final r in asRows(await sb.from('reactions').select('post_id').inFilter('post_id', posts.map((p) => p['id'] as String).toList()))) {
    counts[r['post_id'] as String] = (counts[r['post_id'] as String] ?? 0) + 1;
  }
  return [for (final p in posts) {...p, 'author': names[p['author_id']] ?? 'Member', 'reacted': reacted.contains(p['id']), 'likes': counts[p['id']] ?? 0}];
});

class CommunityScreen extends ConsumerWidget {
  const CommunityScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comms = ref.watch(_communitiesProvider);
    final selected = ref.watch(_selectedCommunityProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const _NewCommunity()),
        icon: const Icon(Icons.group_add),
        label: const Text('New group'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(_communitiesProvider.future),
        child: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
          const SectionHeader('Official announcements'),
          AsyncBody<List<Json>>(
            value: ref.watch(_announcementsFeedProvider),
            onRetry: () => ref.invalidate(_announcementsFeedProvider),
            isEmpty: (d) => d.isEmpty,
            emptyTitle: 'No official announcements',
            builder: (rows) => Column(children: [
              for (final a in rows)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const StatusPill('Official · university', color: OmniColors.tertiary),
                  const SizedBox(height: 6),
                  Text(a['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(a['body'] as String, style: const TextStyle(color: OmniColors.onSurfaceVariant)),
                ]))),
            ]),
          ),
          const SectionHeader('Student communities'),
          const Text('Posts below are written by students and are not official university statements.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
          const SizedBox(height: 8),
          AsyncBody<List<Json>>(
            value: comms,
            onRetry: () => ref.invalidate(_communitiesProvider),
            isEmpty: (d) => d.isEmpty,
            emptyTitle: 'No communities yet',
            emptyMessage: 'Create the first study group.',
            builder: (all) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final c in all)
                  ChoiceChip(
                    avatar: Icon(c['is_private'] == true ? Icons.lock_outline : Icons.groups_outlined, size: 16),
                    label: Text(c['name'] as String),
                    selected: selected == c['id'],
                    onSelected: (_) => ref.read(_selectedCommunityProvider.notifier).state = c['id'] as String,
                  ),
              ]),
              const SizedBox(height: 12),
              if (selected != null) _Feed(community: all.firstWhere((c) => c['id'] == selected, orElse: () => all.first)),
            ]),
          ),
          const SizedBox(height: 80),
        ]),
      ),
    );
  }
}

class _Feed extends ConsumerStatefulWidget {
  const _Feed({required this.community});
  final Json community;
  @override
  ConsumerState<_Feed> createState() => _FeedState();
}

class _FeedState extends ConsumerState<_Feed> {
  final _ctrl = TextEditingController();
  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.community['id'] as String;
    final joined = widget.community['joined'] == true;
    final sb = ref.read(supabaseProvider);
    final posts = ref.watch(_postsProvider(id));
    final tenant = ref.watch(tenantProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (!joined)
        BusyButton(
          label: 'Join ${widget.community['name']}',
          icon: Icons.group_add,
          onPressed: () async {
            try {
              await sb.from('community_memberships').insert({'community_id': id, 'user_id': sb.auth.currentUser!.id, 'role': 'member'});
              ref.invalidate(_communitiesProvider);
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          },
        )
      else
        Row(children: [
          Expanded(child: TextField(controller: _ctrl, maxLength: 5000, maxLines: null, decoration: const InputDecoration(hintText: 'Share something with the group…', counterText: ''))),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Post',
            icon: const Icon(Icons.send),
            onPressed: () async {
              final body = _ctrl.text.trim();
              if (body.isEmpty) return;
              try {
                await sb.from('posts').insert({'university_id': tenant.universityId, 'community_id': id, 'author_id': sb.auth.currentUser!.id, 'body': body});
                _ctrl.clear();
                ref.invalidate(_postsProvider(id));
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
          ),
        ]),
      const SizedBox(height: 12),
      AsyncBody<List<Json>>(
        value: posts,
        onRetry: () => ref.invalidate(_postsProvider(id)),
        isEmpty: (d) => d.isEmpty,
        emptyTitle: 'No posts yet',
        builder: (rows) => Column(children: [
          for (final p in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OmniCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(p['author'] as String, style: const TextStyle(fontWeight: FontWeight.w600))),
                    Text(DateFormat('d MMM HH:mm').format(DateTime.parse(p['created_at'] as String).toLocal()), style: const TextStyle(color: OmniColors.outline, fontSize: 12)),
                  ]),
                  const SizedBox(height: 6),
                  SelectableText(p['body'] as String),
                  Row(children: [
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          if (p['reacted'] == true) {
                            await sb.from('reactions').delete().eq('post_id', p['id']).eq('user_id', sb.auth.currentUser!.id);
                          } else {
                            await sb.from('reactions').insert({'post_id': p['id'], 'user_id': sb.auth.currentUser!.id});
                          }
                          ref.invalidate(_postsProvider(id));
                        } catch (e) {
                          if (context.mounted) showError(context, e);
                        }
                      },
                      icon: Icon(p['reacted'] == true ? Icons.thumb_up : Icons.thumb_up_outlined, size: 16),
                      label: Text('${p['likes']}'),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          await sb.from('saved_posts').upsert({'post_id': p['id'], 'user_id': sb.auth.currentUser!.id}, onConflict: 'post_id,user_id');
                          if (context.mounted) showInfo(context, 'Saved.');
                        } catch (e) {
                          if (context.mounted) showError(context, e);
                        }
                      },
                      icon: const Icon(Icons.bookmark_border, size: 16),
                      label: const Text('Save'),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Report post',
                      icon: const Icon(Icons.flag_outlined, size: 18),
                      onPressed: () => _report(context, sb, tenant.universityId, p['id'] as String),
                    ),
                  ]),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }

  Future<void> _report(BuildContext context, dynamic sb, String uni, String postId) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Report post'),
        content: TextField(controller: reason, maxLength: 500, decoration: const InputDecoration(labelText: 'What is wrong with this post?')),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Report'))],
      ),
    );
    if (ok != true || reason.text.trim().length < 3) return;
    try {
      await sb.from('reports').insert({'university_id': uni, 'post_id': postId, 'reporter_id': sb.auth.currentUser!.id, 'reason': reason.text.trim()});
      if (context.mounted) showInfo(context, 'Thanks — moderators will review this.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

class _NewCommunity extends ConsumerStatefulWidget {
  const _NewCommunity();
  @override
  ConsumerState<_NewCommunity> createState() => _NewCommunityState();
}

class _NewCommunityState extends ConsumerState<_NewCommunity> {
  final _name = TextEditingController();
  bool _private = true;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(tenantProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(OmniSpace.lg, OmniSpace.lg, OmniSpace.lg, MediaQuery.viewInsetsOf(context).bottom + OmniSpace.lg),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _name, maxLength: 60, decoration: const InputDecoration(labelText: 'Group name')),
        SwitchListTile(title: const Text('Private (invite only)'), value: _private, onChanged: (v) => setState(() => _private = v)),
        SizedBox(
          width: double.infinity,
          child: BusyButton(
            label: 'Create study group',
            onPressed: () async {
              if (_name.text.trim().length < 2) return showInfo(context, 'Enter a name.');
              try {
                final sb = ref.read(supabaseProvider);
                await sb.from('communities').insert({'university_id': tenant.universityId, 'name': _name.text.trim(), 'kind': 'study_group', 'is_private': _private, 'created_by': sb.auth.currentUser!.id});
                ref.invalidate(_communitiesProvider);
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
