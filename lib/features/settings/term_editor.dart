import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../schedule/schedule.dart';

class TermEditor extends StatefulWidget {
  const TermEditor({required this.session, super.key});
  final CampusSession session;

  @override
  State<TermEditor> createState() => _TermEditorState();
}

class _TermEditorState extends State<TermEditor> {
  late final _initial = widget.session.data.schedule.term;
  late final _weeks = TextEditingController(text: '${_initial.weeks}');
  late DateTime _startDate = _initial.startDate;
  late bool _weekends = _initial.showWeekends;
  late final _slots = _initial.slots
      .map((slot) => (start: slot.start, end: slot.end))
      .toList();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _weeks.dispose();
    super.dispose();
  }

  Future<void> _pickStartDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(min(1, _startDate.year)),
      lastDate: DateTime(max(9999, _startDate.year), 12, 31),
      helpText: '选择开学日期',
    );
    if (mounted && date != null) setState(() => _startDate = civilDate(date));
  }

  Future<void> _pickTime(int index, bool start) async {
    final slot = _slots[index];
    final minutes = start ? slot.start : slot.end;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      initialEntryMode: TimePickerEntryMode.input,
      helpText: start ? '开始时间' : '结束时间',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (mounted && time != null) {
      final value = time.hour * 60 + time.minute;
      setState(
        () => _slots[index] = start
            ? (start: value, end: slot.end)
            : (start: slot.start, end: value),
      );
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final term = TermSettings(
        startDate: _startDate,
        weeks: int.tryParse(_weeks.text.trim()) ?? 0,
        showWeekends: _weekends,
        slots: _slots.map((slot) => LessonSlot(slot.start, slot.end)).toList(),
      );
      await widget.session.update(
        (data) =>
            data.copyWith(schedule: Schedule(term, data.schedule.courses)),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = messageFor(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('学期与作息')),
    body: PageColumn(
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.date_range_outlined),
            title: const Text('开学日期'),
            subtitle: Text(
              '${dateLabel(_startDate)}（${weekdays[_startDate.weekday - 1]}）'
              '${_startDate.weekday == DateTime.monday ? '' : '\n第 1 周按自然周计算（周一 ${dateLabel(mondayOf(_startDate))} 起）'}',
            ),
            isThreeLine: _startDate.weekday != DateTime.monday,
            trailing: const Icon(Icons.edit_calendar_outlined),
            onTap: _busy ? null : _pickStartDate,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _weeks,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: '学期总周数'),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('在周课表显示周末'),
          value: _weekends,
          onChanged: _busy
              ? null
              : (value) => setState(() => _weekends = value),
        ),
        const SectionTitle('每日节次'),
        for (final (index, slot) in _slots.indexed)
          Row(
            children: [
              SizedBox(width: 50, child: Text('第 ${index + 1} 节')),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _pickTime(index, true),
                  child: Text(clockLabel(slot.start)),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('至'),
              ),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _pickTime(index, false),
                  child: Text(clockLabel(slot.end)),
                ),
              ),
              IconButton(
                tooltip: '移除末节',
                onPressed:
                    _busy || _slots.length == 1 || index != _slots.length - 1
                    ? null
                    : () => setState(() => _slots.removeLast()),
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
        TextButton.icon(
          onPressed: _busy || _slots.length >= 32 || _slots.last.end >= 1439
              ? null
              : () {
                  final start = min(_slots.last.end + 10, 1438);
                  setState(
                    () =>
                        _slots.add((start: start, end: min(start + 45, 1439))),
                  );
                },
          icon: const Icon(Icons.add_rounded),
          label: const Text('添加节次'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 12),
        FormActions(onSave: _save, busy: _busy),
      ],
    ),
  );
}
