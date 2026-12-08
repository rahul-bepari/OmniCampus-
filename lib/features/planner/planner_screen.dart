import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/utils/ids.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';

class TaskItem {
  TaskItem(this.j);
  final Json j;
  String get id => j['id'] as String;
  String get title => j['title'] as String;
  bool get done => j['status'] == 'done';
  int get priority => j['priority'] as int;
  DateTime? get due => j['due_at'] == null ? null : DateTime.parse(j['due_at'] as String).toLocal();
}

final tasksProvider = FutureProvider.autoDispose<List<TaskItem>>((ref) async {
  final t = ref.watch(tenantProvider);
  final rows = await ref.watch(supabaseProvider).from('tasks').select().eq('university_id', t.universityId).order('status', ascending: false).order('due_at', ascending: true, nullsFirst: false);
  return asRows(rows).map(TaskItem.new).toList();
});

class TaskRepo {
  TaskRepo(this.ref);
  final Ref ref;
  /// clientId makes creation idempotent: a double-tap cannot create two tasks.
  Future<void> create({required String universityId, required String clientId, required String title, int priority = 2, DateTime? due}) async {
    final sb = ref.read(supabaseProvider);
    await sb.from('tasks').upsert({
      'university_id': universityId,
      'user_id': sb.auth.currentUser!.id,
      'client_id': clientId,
      'title': title,
      'priority': priority,
      'due_at': due?.toUtc().toIso8601String(),
    }, onConflict: 'user_id,client_id', ignoreDuplicates: true);
    ref.invalidate(tasksProvider);
  }

  Future<void> setDone(String id, bool done) async {
    await ref.read(supabaseProvider).from('tasks').update({'status': done ? 'done' : 'open', 'completed_at': done ? DateTime.now().toUtc().toIso8601String() : null}).eq('id', id);
    ref.invalidate(tasksProvider);
  }

  Future<void> delete(String id) async {
    await ref.read(supabaseProvider).from('tasks').delete().eq('id', id);
    ref.invalidate(tasksProvider);
  }
}

final taskRepoProvider = Provider((ref) => TaskRepo(ref));

class PlannerScreen extends ConsumerWidget {
  const PlannerScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(tasksProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Tasks & study plan')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const _NewTask()),
        icon: const Icon(Icons.add),
        label: const Text('New task'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(tasksProvider.future),
        child: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
          const Text('Personal tasks are private to you and separate from official university deadlines.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
          const SizedBox(height: 12),
          AsyncBody<List<TaskItem>>(
            value: tasks,
            onRetry: () => ref.invalidate(tasksProvider),
            isEmpty: (d) => d.isEmpty,
            emptyTitle: 'No tasks yet',
            emptyMessage: 'Add something you want to get done.',
            builder: (all) {
              final open = all.where((t) => !t.done).toList();
              final done = all.where((t) => t.done).toList();
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${open.length} open · ${done.length} done', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                const SizedBox(height: 8),
                for (final t in [...open, ...done]) _TaskTile(task: t),
              ]);
            },
          ),
          const SizedBox(height: 80),
        ]),
      ),
    );
  }
}

class _TaskTile extends ConsumerWidget {
  const _TaskTile({required this.task});
  final TaskItem task;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = switch (task.priority) { 3 => OmniColors.error, 1 => OmniColors.outline, _ => OmniColors.primaryContainer };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Dismissible(
        key: ValueKey(task.id),
        direction: DismissDirection.endToStart,
        background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), color: OmniColors.error.withOpacity(0.2), child: const Icon(Icons.delete_outline)),
        onDismissed: (_) async {
          try {
            await ref.read(taskRepoProvider).delete(task.id);
          } catch (e) {
            if (context.mounted) showError(context, e);
            ref.invalidate(tasksProvider);
          }
        },
        child: OmniCard(
          accentBar: color,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: CheckboxListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            value: task.done,
            onChanged: (v) async {
              try {
                await ref.read(taskRepoProvider).setDone(task.id, v ?? false);
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
            title: AnimatedDefaultTextStyle(
              duration: OmniMotion.base,
              style: TextStyle(decoration: task.done ? TextDecoration.lineThrough : null, color: task.done ? OmniColors.outline : OmniColors.onSurface, fontWeight: FontWeight.w600),
              child: Text(task.title),
            ),
            subtitle: task.due == null ? null : Text('Due ${DateFormat('EEE d MMM, HH:mm').format(task.due!)}'),
            controlAffinity: ListTileControlAffinity.leading,
          ),
        ),
      ),
    );
  }
}

class _NewTask extends ConsumerStatefulWidget {
  const _NewTask();
  @override
  ConsumerState<_NewTask> createState() => _NewTaskState();
}

class _NewTaskState extends ConsumerState<_NewTask> {
  final _title = TextEditingController();
  final _clientId = newUuid(); // one idempotency key per sheet
  int _priority = 2;
  DateTime? _due;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final d = await showDatePicker(context: context, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 730)), initialDate: _due ?? DateTime.now());
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 17, minute: 0));
    if (t == null) return;
    setState(() => _due = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(tenantProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(OmniSpace.lg, OmniSpace.lg, OmniSpace.lg, MediaQuery.viewInsetsOf(context).bottom + OmniSpace.lg),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('New task', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        TextField(controller: _title, autofocus: true, maxLength: 200, decoration: const InputDecoration(labelText: 'What needs doing?')),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          segments: const [ButtonSegment(value: 1, label: Text('Low')), ButtonSegment(value: 2, label: Text('Normal')), ButtonSegment(value: 3, label: Text('High'))],
          selected: {_priority},
          onSelectionChanged: (s) => setState(() => _priority = s.first),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _pickDue, icon: const Icon(Icons.event), label: Text(_due == null ? 'Add due date' : DateFormat('EEE d MMM, HH:mm').format(_due!))),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: BusyButton(
            label: 'Add task',
            onPressed: () async {
              final title = _title.text.trim();
              if (title.isEmpty) return showInfo(context, 'Enter a title.');
              try {
                await ref.read(taskRepoProvider).create(universityId: tenant.universityId, clientId: _clientId, title: title, priority: _priority, due: _due);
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
