import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../schedule/schedule.dart' show clockLabel, dateLabel, parseClock;
import 'exam_models.dart';

Future<void> openExamEditor(
  BuildContext context,
  CampusSession session,
  DateTime Function() now, {
  CountdownEntry? entry,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _ExamEditorSheet(session, now, entry),
);

class _ExamEditorSheet extends StatefulWidget {
  const _ExamEditorSheet(this.session, this.now, this.entry);
  final CampusSession session;
  final DateTime Function() now;
  final CountdownEntry? entry;

  @override
  State<_ExamEditorSheet> createState() => _ExamEditorSheetState();
}

class _ExamEditorSheetState extends State<_ExamEditorSheet> {
  late final _title = TextEditingController(text: widget.entry?.title);
  late final _location = TextEditingController(text: widget.entry?.location);
  late final _seat = TextEditingController(text: widget.entry?.seat);
  late final _note = TextEditingController(text: widget.entry?.note);
  late final _start = TextEditingController(
    text: _clock(widget.entry?.startMinute),
  );
  late final _end = TextEditingController(
    text: _clock(widget.entry?.endMinute),
  );
  late DateTime _date = widget.entry?.date ?? widget.now();
  late CountdownKind _kind = widget.entry?.kind ?? CountdownKind.exam;
  bool _busy = false;
  String? _error;

  String? _clock(int? minute) => minute == null ? null : clockLabel(minute);

  @override
  void dispose() {
    for (final controller in [_title, _location, _seat, _note, _start, _end]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_date.year < 1900 ? _date.year : 1900),
      lastDate: DateTime(_date.year > 2200 ? _date.year : 2200, 12, 31),
    );
    if (mounted && date != null) setState(() => _date = date);
  }

  Future<void> _pickTime(TextEditingController controller) async {
    var initial = 480;
    try {
      initial = parseClock(controller.text.trim());
    } on FormatException {
      // Use a valid picker default for blank or incomplete text.
    }
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    );
    if (mounted && selected != null) {
      controller.text = clockLabel(selected.hour * 60 + selected.minute);
    }
  }

  int? _parseTime(String value, {bool end = false}) => switch (value.trim()) {
    '' => null,
    '24:00' when end => 1440,
    final time => parseClock(time),
  };

  Future<void> _save() => _run(() async {
    final entry = CountdownEntry(
      id: widget.entry?.id,
      title: _title.text,
      kind: _kind,
      date: _date,
      startMinute: _parseTime(_start.text),
      endMinute: _parseTime(_end.text, end: true),
      location: _location.text,
      seat: _seat.text,
      note: _note.text,
      source: widget.entry?.source ?? CountdownSource.manual,
      updatedAt: widget.now(),
    );
    await widget.session.update(
      (data) => data.copyWith(exams: data.exams.save(entry, widget.now())),
    );
  });

  Future<void> _delete() async {
    final entry = widget.entry;
    if (entry == null || _busy) return;
    final accepted = await confirm(
      context,
      title: '删除这条日程？',
      message: entry.title,
      action: '删除日程',
    );
    if (!mounted || !accepted) return;
    await _run(
      () => widget.session.update(
        (data) =>
            data.copyWith(exams: data.exams.remove(entry.id, widget.now())),
      ),
    );
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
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

  Widget _text(TextEditingController controller, String label, int limit) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TextField(
          controller: controller,
          enabled: !_busy,
          maxLength: limit,
          decoration: InputDecoration(labelText: label, counterText: ''),
        ),
      );

  Widget _time(TextEditingController controller, String label) => TextField(
    controller: controller,
    enabled: !_busy,
    keyboardType: TextInputType.datetime,
    decoration: InputDecoration(
      labelText: label,
      hintText: 'HH:mm',
      suffixIcon: IconButton(
        tooltip: '选择$label',
        onPressed: _busy ? null : () => _pickTime(controller),
        icon: const Icon(Icons.schedule_outlined),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final titles =
        widget.session.data.schedule.courses
            .map((course) => course.title)
            .toSet()
            .toList()
          ..sort();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(widget.entry == null ? '添加日程' : '编辑日程'),
          Wrap(
            spacing: 8,
            children: [
              for (final kind in CountdownKind.values)
                ChoiceChip(
                  label: Text(kind.label),
                  selected: _kind == kind,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _kind = kind),
                ),
            ],
          ),
          _text(_title, '日程名称', 80),
          if (_kind == CountdownKind.exam && titles.isNotEmpty)
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: '从课表选择科目'),
              items: [
                for (final title in titles)
                  DropdownMenuItem(
                    value: title,
                    child: Text(title, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) _title.text = value;
                    },
            ),
          if (_kind == CountdownKind.countdown)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final title in ['英语四级', '英语六级', '放寒假', '返校'])
                  ActionChip(
                    label: Text(title),
                    onPressed: _busy ? null : () => _title.text = title,
                  ),
              ],
            ),
          TextButton.icon(
            onPressed: _busy ? null : _pickDate,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text('日期 ${dateLabel(_date)}'),
          ),
          Row(
            children: [
              Expanded(child: _time(_start, '开始时间')),
              const SizedBox(width: 8),
              Expanded(child: _time(_end, '结束时间')),
            ],
          ),
          _text(_location, '考场 / 地点', 80),
          _text(_seat, '座位号', 24),
          _text(_note, '备注', 120),
          if (_error case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: _busy ? null : _save,
                child: const Text('保存日程'),
              ),
              if (widget.entry != null)
                TextButton(
                  onPressed: _busy ? null : _delete,
                  child: const Text('删除日程'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
