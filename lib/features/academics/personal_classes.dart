import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';
import 'data.dart';

/// Opens the "Add my class" form. Classes added here are private to the student and appear on the
/// Timetable tab and on the Home screen, next to anything the university publishes.
Future<void> showAddClassSheet(BuildContext context) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const AddClassSheet());

Future<void> deletePersonalClass(WidgetRef ref, BuildContext context, String id) async {
  try {
    await ref.read(supabaseProvider).from('personal_classes').delete().eq('id', id);
    ref.invalidate(timetableProvider);
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

class AddClassSheet extends ConsumerStatefulWidget {
  const AddClassSheet({super.key});
  @override
  ConsumerState<AddClassSheet> createState() => _AddClassSheetState();
}

class _AddClassSheetState extends ConsumerState<AddClassSheet> {
  static const _dayOrder = [7, 1, 2, 3, 4, 5, 6]; // Sunday first, like a Bangladeshi university week
  static const _dayShort = {1: 'Mon', 2: 'Tue', 3: 'Wed', 4: 'Thu', 5: 'Fri', 6: 'Sat', 7: 'Sun'};
  final _code = TextEditingController();
  final _title = TextEditingController();
  final _room = TextEditingController();
  final _days = <int>{};
  TimeOfDay _start = const TimeOfDay(hour: 9, minute: 30);
  TimeOfDay _end = const TimeOfDay(hour: 11, minute: 0);
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _title.dispose();
    _room.dispose();
    super.dispose();
  }

  String _fmt(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:00';
  int _mins(TimeOfDay t) => t.hour * 60 + t.minute;

  Future<void> _pick(bool isStart) async {
    final t = await showTimePicker(context: context, initialTime: isStart ? _start : _end);
    if (t == null) return;
    setState(() {
      if (isStart) {
        _start = t;
      } else {
        _end = t;
      }
    });
  }

  Future<void> _save() async {
    final code = _code.text.trim().toUpperCase();
    if (code.isEmpty) return setState(() => _error = 'Enter the course code, for example CSE204.');
    if (_days.isEmpty) return setState(() => _error = 'Pick at least one day.');
    if (_mins(_end) <= _mins(_start)) return setState(() => _error = 'The class must end after it starts.');
    setState(() => _error = null);
    final tenant = ref.read(tenantProvider);
    final room = _room.text.trim();
    try {
      await ref.read(supabaseProvider).from('personal_classes').insert([
        for (final d in (_days.toList()..sort()))
          {
            'university_id': tenant.universityId,
            'code': code,
            'title': _title.text.trim(),
            'weekday': d,
            'starts_at': _fmt(_start),
            'ends_at': _fmt(_end),
            'room': room.isEmpty ? null : room,
          },
      ]);
      ref.invalidate(timetableProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(OmniSpace.margin, 0, OmniSpace.margin, MediaQuery.of(context).viewInsets.bottom + OmniSpace.margin),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Add my class', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Course code (e.g. CSE204)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(controller: _title, decoration: const InputDecoration(labelText: 'Course name (optional)', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: _room, decoration: const InputDecoration(labelText: 'Room (optional)', border: OutlineInputBorder())),
            const SizedBox(height: 16),
            const Text('Days', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in _dayOrder)
                FilterChip(
                  label: Text(_dayShort[d]!),
                  selected: _days.contains(d),
                  onSelected: (on) => setState(() => on ? _days.add(d) : _days.remove(d)),
                ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _pick(true), icon: const Icon(Icons.schedule), label: Text('Starts ${_start.format(context)}'))),
              const SizedBox(width: 12),
              Expanded(child: OutlinedButton.icon(onPressed: () => _pick(false), icon: const Icon(Icons.schedule), label: Text('Ends ${_end.format(context)}'))),
            ]),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: OmniColors.error)),
            ],
            const SizedBox(height: 16),
            SizedBox(width: double.infinity, child: BusyButton(label: 'Add to my timetable', icon: Icons.add, onPressed: _save)),
          ]),
        ),
      ),
    );
  }
}
